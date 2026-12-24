/* Pelican — Stainless Linux initial terminal (X11 + Xft, PTY, bounded scrollback).
 * Kitty is the design reference; this is an original, deliberately small terminal.
 * Escape sequences are treated as untrusted input: bounded state buffers, no
 * shell evaluation, unknown sequences are ignored.
 */
#define _GNU_SOURCE
#include <X11/Xlib.h>
#include <X11/Xft/Xft.h>
#include <X11/Xatom.h>
#include <X11/Xutil.h>
#include <X11/keysym.h>
#include <pty.h>
#include <unistd.h>
#include <fcntl.h>
#include <signal.h>
#include <poll.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <termios.h>
#include <errno.h>
#include <locale.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MAX_SCROLLBACK 2000
#define CSI_MAX 64
#define OSC_MAX 256

typedef struct { uint32_t *c; } Line;

static Display *dpy;
static int scr;
static Window win;
static XftDraw *xdraw;
static XftFont *font;
static XftColor col_fg, col_bg, col_cur;
static Visual *visual;
static Colormap cmap;

static int cols = 80, rows = 24, total = 0, top = 0;
static Line *buf = NULL;
static int crow = 0, ccol = 0;
static int vscroll = 0;
static int cw = 8, ch = 16, ascent = 12;
static int font_size = 10;
static int master_fd = -1;
static volatile sig_atomic_t child_dead = 0;
static pid_t child_pid = -1;
static char title[200] = "Pelican";

/* parser state */
enum { S_NORMAL, S_ESC, S_CSI, S_OSC, S_OSC_ESC, S_CHARSET };
static int pstate = S_NORMAL;
static char csi[CSI_MAX]; static int csi_len = 0;
static char osc[OSC_MAX]; static int osc_len = 0;
static unsigned char u8buf[4]; static int u8len = 0, u8need = 0;

/* selection / clipboard */
static Atom a_clipboard, a_primary, a_utf8, a_targets, a_prop;
static int sel_active = 0, sel_dragging = 0;
static int sel_sidx, sel_scol, sel_eidx, sel_ecol;
static char *sel_text = NULL;

static void on_sigchld(int sig) { (void)sig; child_dead = 1; }

static Line *line_at(int idx)
{
	int i = ((idx % total) + total) % total;
	return &buf[i];
}

static void line_clear(Line *l)
{
	for (int i = 0; i < cols; i++) l->c[i] = ' ';
}

static void buffer_alloc(void)
{
	total = rows + MAX_SCROLLBACK;
	buf = calloc((size_t)total, sizeof(Line));
	if (!buf) { fprintf(stderr, "pelican: out of memory\n"); exit(1); }
	for (int i = 0; i < total; i++) {
		buf[i].c = malloc(sizeof(uint32_t) * (size_t)cols);
		if (!buf[i].c) { fprintf(stderr, "pelican: out of memory\n"); exit(1); }
		line_clear(&buf[i]);
	}
	top = 0; crow = 0; ccol = 0; vscroll = 0;
}

static void buffer_resize(int newcols, int newrows)
{
	if (newcols < 2) newcols = 2;
	if (newrows < 2) newrows = 2;
	int oldcols = cols, oldrows = rows, oldtotal = total, oldtop = top;
	Line *oldbuf = buf;
	cols = newcols; rows = newrows; total = rows + MAX_SCROLLBACK;
	buf = calloc((size_t)total, sizeof(Line));
	if (!buf) { fprintf(stderr, "pelican: out of memory\n"); exit(1); }
	for (int i = 0; i < total; i++) {
		buf[i].c = malloc(sizeof(uint32_t) * (size_t)cols);
		if (!buf[i].c) { fprintf(stderr, "pelican: out of memory\n"); exit(1); }
		line_clear(&buf[i]);
	}
	int keep = oldrows < rows ? oldrows : rows;
	for (int r = 0; r < keep; r++) {
		Line *src = &oldbuf[((oldtop + r) % oldtotal + oldtotal) % oldtotal];
		Line *dst = &buf[r];
		int n = oldcols < cols ? oldcols : cols;
		for (int i = 0; i < n; i++) dst->c[i] = src->c[i];
	}
	for (int i = 0; i < oldtotal; i++) free(oldbuf[i].c);
	free(oldbuf);
	top = 0; vscroll = 0;
	if (crow >= rows) crow = rows - 1;
	if (ccol >= cols) ccol = cols - 1;
}

static void scroll_up(int n)
{
	if (n <= 0) return;
	if (n > rows) n = rows;
	for (int i = 0; i < n; i++) {
		top = (top + 1) % total;
		line_clear(line_at((top + rows - 1) % total));
	}
}

static void scroll_down(int n)
{
	if (n <= 0) return;
	if (n > rows) n = rows;
	for (int i = 0; i < n; i++) {
		top = (top - 1 + total) % total;
		line_clear(line_at(top));
	}
}

static void copy_line(Line *dst, Line *src)
{
	for (int i = 0; i < cols; i++) dst->c[i] = src->c[i];
}

static void shift_lines_down(int start, int n)
{
	for (int r = rows - 1; r >= start + n; r--)
		copy_line(line_at((top + r) % total), line_at((top + r - n) % total));
	for (int r = start; r < start + n && r < rows; r++)
		line_clear(line_at((top + r) % total));
}

static void shift_lines_up(int start, int n)
{
	for (int r = start; r + n < rows; r++)
		copy_line(line_at((top + r) % total), line_at((top + r + n) % total));
	for (int r = rows - n; r < rows; r++)
		if (r >= start) line_clear(line_at((top + r) % total));
}

static Line *cur_line(void)
{
	return line_at((top + crow) % total);
}

static void linefeed(void)
{
	if (crow == rows - 1) scroll_up(1);
	else crow++;
}

static void put_char(uint32_t cp)
{
	if (cp == 0) return;
	if (ccol >= cols) { ccol = 0; linefeed(); }
	cur_line()->c[ccol] = cp;
	ccol++;
}

static void control_byte(unsigned char b)
{
	switch (b) {
	case '\n': linefeed(); break;
	case '\r': ccol = 0; break;
	case '\b': if (ccol > 0) ccol--; break;
	case '\t': ccol = (ccol / 8 + 1) * 8; if (ccol >= cols) ccol = cols - 1; break;
	default: break;
	}
}

static void handle_csi(char f)
{
	int p[8]; int np = 0, v = 0, seen = 0;
	for (int i = 0; i < csi_len; i++) {
		char c = csi[i];
		if (c >= '0' && c <= '9') { v = v * 10 + (c - '0'); seen = 1; }
		else if (c == ';') { if (np < 8) p[np++] = seen ? v : 0; v = 0; seen = 0; }
	}
	if (np < 8) p[np++] = seen ? v : 0;
	int a = np > 0 ? p[0] : 0;
	int b = np > 1 ? p[1] : 0;
	int n = a > 0 ? a : 1;

	switch (f) {
	case 'A': crow -= n; if (crow < 0) crow = 0; break;
	case 'B': crow += n; if (crow >= rows) crow = rows - 1; break;
	case 'C': ccol += n; if (ccol > cols) ccol = cols; break;
	case 'D': ccol -= n; if (ccol < 0) ccol = 0; break;
	case 'E': crow += n; if (crow >= rows) crow = rows - 1; ccol = 0; break;
	case 'F': crow -= n; if (crow < 0) crow = 0; ccol = 0; break;
	case 'G': ccol = n - 1; if (ccol < 0) ccol = 0; if (ccol >= cols) ccol = cols - 1; break;
	case 'd': crow = n - 1; if (crow < 0) crow = 0; if (crow >= rows) crow = rows - 1; break;
	case 'H': case 'f':
		crow = (a ? a : 1) - 1; ccol = (b ? b : 1) - 1;
		if (crow < 0) crow = 0; if (crow >= rows) crow = rows - 1;
		if (ccol < 0) ccol = 0; if (ccol >= cols) ccol = cols - 1;
		break;
	case 'J': {
		int mode = a;
		if (mode == 2 || mode == 3) {
			for (int r = 0; r < rows; r++) line_clear(line_at((top + r) % total));
		} else if (mode == 0) {
			Line *l = cur_line();
			int c0 = ccol < cols ? ccol : cols - 1;
			for (int i = c0; i < cols; i++) l->c[i] = ' ';
			for (int r = crow + 1; r < rows; r++) line_clear(line_at((top + r) % total));
		} else if (mode == 1) {
			Line *l = cur_line();
			for (int i = 0; i < ccol && i < cols; i++) l->c[i] = ' ';
			for (int r = 0; r < crow; r++) line_clear(line_at((top + r) % total));
		}
	} break;
	case 'K': {
		Line *l = cur_line();
		int c0 = ccol < cols ? ccol : cols - 1;
		if (a == 0) { for (int i = c0; i < cols; i++) l->c[i] = ' '; }
		else if (a == 1) { for (int i = 0; i < c0; i++) l->c[i] = ' '; }
		else line_clear(l);
	} break;
	case 'L': if (n > rows - crow) n = rows - crow; shift_lines_down(crow, n); break;
	case 'M': if (n > rows - crow) n = rows - crow; shift_lines_up(crow, n); break;
	case 'P': {
		Line *l = cur_line();
		int c0 = ccol < cols ? ccol : cols - 1;
		for (int i = c0; i < cols; i++) l->c[i] = (i + n < cols) ? l->c[i + n] : ' ';
	} break;
	case '@': {
		Line *l = cur_line();
		int c0 = ccol < cols ? ccol : cols - 1;
		for (int i = cols - 1; i >= c0; i--) l->c[i] = (i - n >= c0) ? l->c[i - n] : ' ';
	} break;
	case 'X': {
		Line *l = cur_line();
		int c0 = ccol < cols ? ccol : cols - 1;
		for (int i = c0; i < c0 + n && i < cols; i++) l->c[i] = ' ';
	} break;
	case 'S': scroll_up(n); break;
	case 'T': scroll_down(n); break;
	default: break; /* SGR (m), modes (h/l), queries: ignored safely */
	}
}

static void finish_osc(void)
{
	if (osc_len > 2 && (osc[0] == '0' || osc[0] == '2') && osc[1] == ';') {
		int n = osc_len - 2;
		if (n > (int)sizeof(title) - 1) n = (int)sizeof(title) - 1;
		memcpy(title, osc + 2, (size_t)n);
		title[n] = 0;
		for (int i = 0; i < n; i++)
			if ((unsigned char)title[i] < 0x20) title[i] = ' ';
		XStoreName(dpy, win, title);
	}
}

static uint32_t decode_u8(void)
{
	uint32_t cp;
	if (u8need == 1) cp = ((uint32_t)(u8buf[0] & 0x1F) << 6) | (uint32_t)(u8buf[1] & 0x3F);
	else if (u8need == 2)
		cp = ((uint32_t)(u8buf[0] & 0x0F) << 12) | ((uint32_t)(u8buf[1] & 0x3F) << 6) |
		     (uint32_t)(u8buf[2] & 0x3F);
	else
		cp = ((uint32_t)(u8buf[0] & 0x07) << 18) | ((uint32_t)(u8buf[1] & 0x3F) << 12) |
		     ((uint32_t)(u8buf[2] & 0x3F) << 6) | (uint32_t)(u8buf[3] & 0x3F);
	return cp;
}

static void feed_byte(unsigned char b)
{
	switch (pstate) {
	case S_NORMAL:
		if (b == 0x1b) { pstate = S_ESC; return; }
		if (b < 0x20 || b == 0x7f) { control_byte(b); return; }
		if (b < 0x80) { put_char(b); return; }
		if (u8need > 0) {
			if ((b & 0xC0) == 0x80) {
				u8buf[u8len++] = b;
				if (u8len == u8need + 1) {
					uint32_t cp = decode_u8();
					if (cp >= 0x20 && cp != 0xFFFD && cp < 0x110000) put_char(cp);
					u8need = 0;
				}
			} else {
				u8need = 0;
			}
			return;
		}
		if ((b & 0xE0) == 0xC0) { u8buf[0] = b; u8len = 1; u8need = 1; }
		else if ((b & 0xF0) == 0xE0) { u8buf[0] = b; u8len = 1; u8need = 2; }
		else if ((b & 0xF8) == 0xF0) { u8buf[0] = b; u8len = 1; u8need = 3; }
		return;
	case S_ESC:
		if (b == '[') { pstate = S_CSI; csi_len = 0; }
		else if (b == ']') { pstate = S_OSC; osc_len = 0; }
		else if (b == '(' || b == ')' || b == '*' || b == '+') { pstate = S_CHARSET; }
		else if (b == 'M') { if (crow == 0) scroll_down(1); else crow--; pstate = S_NORMAL; }
		else if (b == 'D') { linefeed(); pstate = S_NORMAL; }
		else if (b == 'E') { ccol = 0; linefeed(); pstate = S_NORMAL; }
		else { pstate = S_NORMAL; }
		return;
	case S_CHARSET:
		pstate = S_NORMAL;
		return;
	case S_CSI:
		if (b >= 0x40 && b <= 0x7E) { handle_csi((char)b); pstate = S_NORMAL; return; }
		if (csi_len < CSI_MAX - 1) csi[csi_len++] = (char)b;
		return;
	case S_OSC:
		if (b == 0x07) { finish_osc(); pstate = S_NORMAL; return; }
		if (b == 0x1b) { pstate = S_OSC_ESC; return; }
		if (osc_len < OSC_MAX - 1) osc[osc_len++] = (char)b;
		return;
	case S_OSC_ESC:
		if (b == '\\') finish_osc();
		pstate = S_NORMAL;
		return;
	}
}

static int encode_utf8(uint32_t cp, char *out)
{
	if (cp < 0x80) { out[0] = (char)cp; return 1; }
	if (cp < 0x800) {
		out[0] = (char)(0xC0 | (cp >> 6));
		out[1] = (char)(0x80 | (cp & 0x3F));
		return 2;
	}
	if (cp < 0x10000) {
		out[0] = (char)(0xE0 | (cp >> 12));
		out[1] = (char)(0x80 | ((cp >> 6) & 0x3F));
		out[2] = (char)(0x80 | (cp & 0x3F));
		return 3;
	}
	out[0] = (char)(0xF0 | (cp >> 18));
	out[1] = (char)(0x80 | ((cp >> 12) & 0x3F));
	out[2] = (char)(0x80 | ((cp >> 6) & 0x3F));
	out[3] = (char)(0x80 | (cp & 0x3F));
	return 4;
}

static void render(void)
{
	int w = cols * cw, h = rows * ch;
	char s[8];
	XftDrawRect(xdraw, &col_bg, 0, 0, w, h);
	for (int r = 0; r < rows; r++) {
		int idx = ((top + r - vscroll) % total + total) % total;
		Line *l = &buf[idx];
		int y = r * ch + ascent;
		for (int c = 0; c < cols; c++) {
			uint32_t cp = l->c[c];
			if (cp == ' ' || cp == 0) continue;
			int len = encode_utf8(cp, s);
			XftDrawStringUtf8(xdraw, &col_fg, font, c * cw, y, (const FcChar8 *)s, len);
		}
	}
	if (vscroll == 0) {
		int cc = ccol >= cols ? cols - 1 : ccol;
		int x = cc * cw, y = crow * ch;
		uint32_t cp = cur_line()->c[cc];
		XftDrawRect(xdraw, &col_cur, x, y, cw, ch);
		if (cp != ' ' && cp != 0) {
			int len = encode_utf8(cp, s);
			XftDrawStringUtf8(xdraw, &col_bg, font, x, y + ascent, (const FcChar8 *)s, len);
		}
	}
	XFlush(dpy);
}

static void load_font(void)
{
	char pat[128];
	snprintf(pat, sizeof pat, "DejaVu Sans Mono:size=%d", font_size);
	XftFont *f = XftFontOpenName(dpy, scr, pat);
	if (!f) f = XftFontOpenName(dpy, scr, "monospace:size=10");
	if (!f) { fprintf(stderr, "pelican: no usable font\n"); exit(1); }
	if (font) XftFontClose(dpy, font);
	font = f;
	cw = font->max_advance_width > 0 ? font->max_advance_width : 8;
	ascent = font->ascent;
	ch = font->ascent + font->descent;
	if (ch <= 0) ch = 16;
}

static void pty_write(const char *data, size_t len)
{
	size_t off = 0;
	while (off < len && master_fd >= 0) {
		ssize_t n = write(master_fd, data + off, len - off);
		if (n > 0) { off += (size_t)n; continue; }
		if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
			struct pollfd p = { master_fd, POLLOUT, 0 };
			if (poll(&p, 1, 100) <= 0) break;
			continue;
		}
		break;
	}
}

static void resize_pty(void)
{
	struct winsize ws;
	memset(&ws, 0, sizeof ws);
	ws.ws_row = (unsigned short)rows;
	ws.ws_col = (unsigned short)cols;
	if (master_fd >= 0) ioctl(master_fd, TIOCSWINSZ, &ws);
}

static void start_pty(void)
{
	int m, s;
	struct winsize ws;
	memset(&ws, 0, sizeof ws);
	ws.ws_row = (unsigned short)rows;
	ws.ws_col = (unsigned short)cols;
	if (openpty(&m, &s, NULL, NULL, &ws) < 0) { perror("openpty"); exit(1); }
	child_pid = fork();
	if (child_pid == 0) {
		close(m);
		setsid();
		ioctl(s, TIOCSCTTY, 0);
		dup2(s, 0); dup2(s, 1); dup2(s, 2);
		if (s > 2) close(s);
		setenv("TERM", "xterm-256color", 1);
		setenv("COLORTERM", "truecolor", 1);
		execl("/usr/bin/fish", "fish", "-i", (char *)NULL);
		execl("/bin/sh", "sh", "-i", (char *)NULL);
		_exit(127);
	}
	close(s);
	master_fd = m;
	fcntl(master_fd, F_SETFL, fcntl(master_fd, F_GETFL) | O_NONBLOCK);
}

static void selection_to_string(void)
{
	free(sel_text);
	sel_text = NULL;
	int s_abs = ((sel_sidx - top) % total + total) % total;
	int e_abs = ((sel_eidx - top) % total + total) % total;
	int sc = sel_scol, ec = sel_ecol;
	if (s_abs > e_abs || (s_abs == e_abs && sc > ec)) {
		int t;
		t = s_abs; s_abs = e_abs; e_abs = t;
		t = sc; sc = ec; ec = t;
	}
	size_t cap = 1024 + (size_t)(e_abs - s_abs + 1) * (size_t)(cols + 1);
	char *out = malloc(cap);
	if (!out) return;
	size_t o = 0;
	for (int a = s_abs; a <= e_abs; a++) {
		Line *l = &buf[(top + a) % total];
		int c0 = (a == s_abs) ? sc : 0;
		int c1 = (a == e_abs) ? ec : cols - 1;
		if (c0 < 0) c0 = 0;
		if (c1 >= cols) c1 = cols - 1;
		while (c1 >= c0 && (l->c[c1] == ' ' || l->c[c1] == 0)) c1--;
		for (int c = c0; c <= c1; c++) {
			if (o + 8 >= cap) break;
			o += (size_t)encode_utf8(l->c[c], out + o);
		}
		if (a != e_abs && o + 2 < cap) out[o++] = '\n';
	}
	out[o] = 0;
	sel_text = out;
}

static void own_selection(Atom sel)
{
	if (!sel_text) return;
	XSetSelectionOwner(dpy, sel, win, CurrentTime);
}

static void paste_from(Atom sel)
{
	XConvertSelection(dpy, sel, a_utf8, a_prop, win, CurrentTime);
}

static void handle_key(XKeyEvent *ev)
{
	char buf[32];
	KeySym ks = NoSymbol;
	int n = XLookupString(ev, buf, sizeof buf - 1, &ks, NULL);
	if (n < 0) n = 0;
	buf[n] = 0;

	if ((ev->state & ControlMask) && (ev->state & ShiftMask)) {
		if (ks == XK_C || ks == XK_c) {
			if (sel_active) { selection_to_string(); own_selection(a_clipboard); }
			return;
		}
		if (ks == XK_V || ks == XK_v) { paste_from(a_clipboard); return; }
		if (ks == XK_plus || ks == XK_equal) {
			if (font_size < 24) { font_size++; load_font(); }
			return;
		}
		if (ks == XK_minus) { if (font_size > 6) { font_size--; load_font(); } return; }
		if (ks == XK_0) { font_size = 10; load_font(); return; }
	}
	if (ks == XK_Page_Up && (ev->state & ShiftMask)) {
		vscroll += rows / 2;
		if (vscroll > MAX_SCROLLBACK - rows) vscroll = MAX_SCROLLBACK - rows;
		render();
		return;
	}
	if (ks == XK_Page_Down && (ev->state & ShiftMask)) {
		vscroll -= rows / 2;
		if (vscroll < 0) vscroll = 0;
		render();
		return;
	}
	if (ks == XK_Insert && (ev->state & ShiftMask)) { paste_from(a_primary); return; }
	vscroll = 0;

	const char *seq = NULL;
	switch (ks) {
	case XK_Up: seq = "\x1b[A"; break;
	case XK_Down: seq = "\x1b[B"; break;
	case XK_Right: seq = "\x1b[C"; break;
	case XK_Left: seq = "\x1b[D"; break;
	case XK_Home: seq = "\x1b[H"; break;
	case XK_End: seq = "\x1b[F"; break;
	case XK_Insert: seq = "\x1b[2~"; break;
	case XK_Delete: seq = "\x1b[3~"; break;
	case XK_Prior: seq = "\x1b[5~"; break;
	case XK_Next: seq = "\x1b[6~"; break;
	case XK_F1: seq = "\x1bOP"; break;
	case XK_F2: seq = "\x1bOQ"; break;
	case XK_F3: seq = "\x1bOR"; break;
	case XK_F4: seq = "\x1bOS"; break;
	case XK_F5: seq = "\x1b[15~"; break;
	case XK_F6: seq = "\x1b[17~"; break;
	case XK_F7: seq = "\x1b[18~"; break;
	case XK_F8: seq = "\x1b[19~"; break;
	case XK_F9: seq = "\x1b[20~"; break;
	case XK_F10: seq = "\x1b[21~"; break;
	case XK_F11: seq = "\x1b[23~"; break;
	case XK_F12: seq = "\x1b[24~"; break;
	default: break;
	}
	if (seq) { pty_write(seq, strlen(seq)); return; }
	if (n > 0) pty_write(buf, (size_t)n);
}

static void cell_from_xy(int x, int y, int *idx, int *col, int *row)
{
	int r = y / ch;
	int c = x / cw;
	if (r < 0) r = 0;
	if (r >= rows) r = rows - 1;
	if (c < 0) c = 0;
	if (c >= cols) c = cols - 1;
	*row = r;
	*col = c;
	*idx = ((top + r - vscroll) % total + total) % total;
}

static void handle_event(XEvent *ev)
{
	switch (ev->type) {
	case Expose:
		if (ev->xexpose.count == 0) render();
		break;
	case ConfigureNotify: {
		int nc = ev->xconfigure.width / cw;
		int nr = ev->xconfigure.height / ch;
		if (nc < 2) nc = 2;
		if (nr < 2) nr = 2;
		if (nc != cols || nr != rows) {
			buffer_resize(nc, nr);
			resize_pty();
			render();
		}
	} break;
	case KeyPress:
		handle_key(&ev->xkey);
		break;
	case ButtonPress: {
		int idx, col, row;
		if (ev->xbutton.button == Button1) {
			cell_from_xy(ev->xbutton.x, ev->xbutton.y, &idx, &col, &row);
			sel_active = 1; sel_dragging = 1;
			sel_sidx = idx; sel_scol = col;
			sel_eidx = idx; sel_ecol = col;
		} else if (ev->xbutton.button == Button4) {
			vscroll += 3; if (vscroll > MAX_SCROLLBACK - rows) vscroll = MAX_SCROLLBACK - rows;
			render();
		} else if (ev->xbutton.button == Button5) {
			vscroll -= 3; if (vscroll < 0) vscroll = 0;
			render();
		}
	} break;
	case MotionNotify:
		if (sel_dragging) {
			int idx, col, row;
			cell_from_xy(ev->xmotion.x, ev->xmotion.y, &idx, &col, &row);
			sel_eidx = idx; sel_ecol = col;
		}
		break;
	case ButtonRelease:
		if (ev->xbutton.button == Button1 && sel_dragging) {
			sel_dragging = 0;
			if (sel_sidx == sel_eidx && sel_scol == sel_ecol) {
				sel_active = 0;
			} else {
				selection_to_string();
				own_selection(a_primary);
				own_selection(a_clipboard);
			}
		}
		break;
	case SelectionClear:
		if (ev->xselectionclear.selection == a_clipboard || ev->xselectionclear.selection == a_primary)
			sel_active = 0;
		break;
	case SelectionRequest: {
		XSelectionRequestEvent *r = &ev->xselectionrequest;
		XEvent resp;
		memset(&resp, 0, sizeof resp);
		resp.xselection.type = SelectionNotify;
		resp.xselection.requestor = r->requestor;
		resp.xselection.selection = r->selection;
		resp.xselection.target = r->target;
		resp.xselection.time = r->time;
		resp.xselection.property = None;
		Atom prop = r->property == None ? a_prop : r->property;
		if (r->target == a_targets) {
			Atom list[2] = { a_utf8, XA_STRING };
			XChangeProperty(dpy, r->requestor, prop, XA_ATOM, 32, PropModeReplace,
			                (unsigned char *)list, 2);
			resp.xselection.property = prop;
		} else if ((r->target == a_utf8 || r->target == XA_STRING) && sel_text) {
			XChangeProperty(dpy, r->requestor, prop, r->target, 8, PropModeReplace,
			                (const unsigned char *)sel_text, (int)strlen(sel_text));
			resp.xselection.property = prop;
		}
		XSendEvent(dpy, r->requestor, False, NoEventMask, &resp);
		XFlush(dpy);
	} break;
	case SelectionNotify:
		if (ev->xselection.property != None) {
			Atom actual; int format; unsigned long nitems, after; unsigned char *data = NULL;
			if (XGetWindowProperty(dpy, win, ev->xselection.property, 0, 1 << 20, True,
			                       AnyPropertyType, &actual, &format, &nitems, &after, &data) == Success
			    && data) {
				if (nitems > 0) pty_write((const char *)data, (size_t)nitems);
				XFree(data);
			}
		}
		break;
	case ClientMessage:
		if ((Atom)ev->xclient.data.l[0] == XInternAtom(dpy, "WM_DELETE_WINDOW", False))
			exit(0);
		break;
	case FocusIn:
		render();
		break;
	default:
		break;
	}
}

static void pty_drain(void)
{
	char b[4096];
	for (;;) {
		ssize_t n = read(master_fd, b, sizeof b);
		if (n > 0) {
			for (ssize_t i = 0; i < n; i++) feed_byte((unsigned char)b[i]);
			continue;
		}
		break;
	}
}

int main(void)
{
	setlocale(LC_CTYPE, "");
	signal(SIGCHLD, on_sigchld);
	signal(SIGPIPE, SIG_IGN);

	dpy = XOpenDisplay(NULL);
	if (!dpy) { fprintf(stderr, "pelican: cannot open display\n"); return 1; }
	scr = DefaultScreen(dpy);
	visual = DefaultVisual(dpy, scr);
	cmap = DefaultColormap(dpy, scr);
	XftColorAllocName(dpy, visual, cmap, "#cfdde5", &col_fg);
	XftColorAllocName(dpy, visual, cmap, "#0d1a21", &col_bg);
	XftColorAllocName(dpy, visual, cmap, "#2f9bc0", &col_cur);

	load_font();
	cols = 900 / cw; if (cols < 20) cols = 20;
	rows = 540 / ch; if (rows < 5) rows = 5;
	buffer_alloc();

	win = XCreateSimpleWindow(dpy, RootWindow(dpy, scr), 0, 0,
	                          (unsigned)(cols * cw), (unsigned)(rows * ch), 0, 0, 0);
	XStoreName(dpy, win, title);
	XClassHint hint;
	hint.res_name = (char *)"pelican";
	hint.res_class = (char *)"Pelican";
	XSetClassHint(dpy, win, &hint);
	Atom wm_delete = XInternAtom(dpy, "WM_DELETE_WINDOW", False);
	XSetWMProtocols(dpy, win, &wm_delete, 1);
	XSelectInput(dpy, win, ExposureMask | KeyPressMask | ButtonPressMask | ButtonReleaseMask |
	                       PointerMotionMask | StructureNotifyMask | FocusChangeMask);

	xdraw = XftDrawCreate(dpy, win, visual, cmap);
	a_clipboard = XInternAtom(dpy, "CLIPBOARD", False);
	a_primary = XInternAtom(dpy, "PRIMARY", False);
	a_utf8 = XInternAtom(dpy, "UTF8_STRING", False);
	a_targets = XInternAtom(dpy, "TARGETS", False);
	a_prop = XInternAtom(dpy, "PELICAN_SELECTION", False);

	XMapWindow(dpy, win);
	start_pty();
	render();

	int xfd = ConnectionNumber(dpy);
	for (;;) {
		while (XPending(dpy)) {
			XEvent ev;
			XNextEvent(dpy, &ev);
			handle_event(&ev);
		}
		if (child_dead) { pty_drain(); render(); break; }
		struct pollfd pfd[2];
		pfd[0].fd = xfd; pfd[0].events = POLLIN; pfd[0].revents = 0;
		pfd[1].fd = master_fd; pfd[1].events = POLLIN; pfd[1].revents = 0;
		int r = poll(pfd, 2, 50);
		if (r > 0) {
			if (pfd[1].revents & POLLIN) { pty_drain(); render(); }
			if (pfd[1].revents & (POLLHUP | POLLERR)) {
				if (child_dead) { pty_drain(); render(); break; }
			}
		}
	}
	return 0;
}
