/* Stainless Snapshots — graphical front end for stainless-txn (X11 + Xft).
 * Shows boot health, safe-mode state and committed transactions; begins,
 * commits, aborts and restores transactions and clears safe mode by calling
 * the same stainless-txn engine as the command line. No extra packages.
 */
#define _GNU_SOURCE
#include <X11/Xlib.h>
#include <X11/Xft/Xft.h>
#include <X11/Xatom.h>
#include <X11/Xutil.h>
#include <X11/keysym.h>
#include <locale.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/wait.h>

#define MAX_ITEMS 64
#define MAX_LINE 512
#define OUT_CAP 8192

static Display *dpy;
static int scr;
static Window win;
static Visual *visual;
static Colormap cmap;
static XftDraw *xdraw;
static XftFont *font;
static XftColor col_bg, col_fg, col_bright, col_sel, col_dim;
static int win_w = 920, win_h = 620, cw = 8, ch = 16, ascent = 12;
static int wm_delete;

static char status_text[OUT_CAP] = "Loading...";
static char items[MAX_ITEMS][MAX_LINE];
static char ids[MAX_ITEMS][128];
static int nitems = 0, sel = 0, scroll_top = 0;
static char out_text[OUT_CAP];
static char status_msg[256] = "Ready";
static int safe_mode_on = 0;

enum { MODE_NORMAL, MODE_INPUT, MODE_CONFIRM };
enum { A_NONE, A_BEGIN, A_COMMIT, A_ABORT, A_RESTORE, A_CLEAR };

static int mode = MODE_NORMAL;
static int action = A_NONE;
static int confirm_action = A_NONE;
static char prompt[256];
static char input[512];
static size_t input_len = 0;

static void run_capture(const char *cmd, char *buf, size_t cap, int *rc)
{
	FILE *f = popen(cmd, "r");
	if (!f) {
		snprintf(buf, cap, "cannot run command");
		if (rc) *rc = 127;
		return;
	}
	size_t len = 0;
	int c;
	while ((c = fgetc(f)) != EOF) {
		if (len < cap - 1) buf[len++] = (char)c;
	}
	buf[len] = '\0';
	while (len > 0 && (buf[len - 1] == '\n' || buf[len - 1] == '\r'))
		buf[--len] = '\0';
	int st = pclose(f);
	if (rc) *rc = (st != -1 && WIFEXITED(st)) ? WEXITSTATUS(st) : 1;
}

static void cat_quoted(char *dst, size_t cap, const char *src)
{
	size_t used = strlen(dst);
	if (used + 4 >= cap) return;
	dst[used++] = '\'';
	for (const char *p = src; *p && used + 6 < cap; p++) {
		if (*p == '\'') {
			memcpy(dst + used, "'\\''", 4);
			used += 4;
		} else {
			dst[used++] = *p;
		}
	}
	dst[used++] = '\'';
	dst[used] = '\0';
}

static void reload_state(void)
{
	char raw[OUT_CAP];
	run_capture("stainless-txn status 2>&1", raw, sizeof raw, NULL);
	snprintf(status_text, sizeof status_text, "%s", raw);
	safe_mode_on = strstr(raw, "safe_mode=1") != NULL;

	run_capture("stainless-txn list 2>&1", raw, sizeof raw, NULL);
	nitems = 0;
	sel = 0;
	scroll_top = 0;
	char *save = NULL;
	for (char *line = strtok_r(raw, "\n", &save); line && nitems < MAX_ITEMS;
	     line = strtok_r(NULL, "\n", &save)) {
		if (strncmp(line, "tx-", 3) != 0) continue;
		char id[128];
		size_t i = 0;
		while (line[i] && line[i] != ' ' && i + 1 < sizeof id) {
			id[i] = line[i];
			i++;
		}
		id[i] = '\0';
		snprintf(ids[nitems], sizeof ids[nitems], "%s", id);
		snprintf(items[nitems], sizeof items[nitems], "%s", line);
		nitems++;
	}
	if (safe_mode_on)
		snprintf(status_msg, sizeof status_msg, "SAFE MODE active - fix the cause, then clear safe mode");
	else if (nitems == 0)
		snprintf(status_msg, sizeof status_msg, "No committed transactions yet (press b to begin one)");
	else
		snprintf(status_msg, sizeof status_msg, "%d committed transaction%s", nitems, nitems == 1 ? "" : "s");
}

static void run_txn(const char *verb, const char *cmd)
{
	char raw[OUT_CAP];
	int rc = 0;
	run_capture(cmd, raw, sizeof raw, &rc);
	reload_state();
	snprintf(out_text, sizeof out_text, "%s", raw[0] ? raw : verb);
	snprintf(status_msg, sizeof status_msg, "%s", rc == 0 ? verb : "Command failed - see output");
}

static void begin_input(int act, const char *pr)
{
	action = act;
	mode = MODE_INPUT;
	snprintf(prompt, sizeof prompt, "%s", pr);
	input[0] = '\0';
	input_len = 0;
}

static void begin_confirm(int act, const char *msg)
{
	confirm_action = act;
	mode = MODE_CONFIRM;
	snprintf(prompt, sizeof prompt, "%s", msg);
}

static void process_input(void)
{
	int act = action;
	char val[512];
	snprintf(val, sizeof val, "%s", input);
	mode = MODE_NORMAL;
	action = A_NONE;
	if (act == A_BEGIN) {
		if (!val[0]) {
			snprintf(status_msg, sizeof status_msg, "Cancelled");
			return;
		}
		char cmd[1024] = "stainless-txn begin ";
		cat_quoted(cmd, sizeof cmd, val);
		strncat(cmd, " 2>&1", sizeof cmd - strlen(cmd) - 1);
		run_txn("Transaction begun", cmd);
		return;
	}
	if (act == A_COMMIT) {
		char cmd[1024] = "stainless-txn commit";
		if (val[0]) {
			strncat(cmd, " ", sizeof cmd - strlen(cmd) - 1);
			cat_quoted(cmd, sizeof cmd, val);
		}
		strncat(cmd, " 2>&1", sizeof cmd - strlen(cmd) - 1);
		run_txn("Transaction committed", cmd);
		return;
	}
}

static void process_confirm(int key)
{
	int act = confirm_action;
	mode = MODE_NORMAL;
	confirm_action = A_NONE;
	if (key != 'y' && key != 'Y' && key != '\r' && key != '\n') {
		snprintf(status_msg, sizeof status_msg, "Cancelled");
		return;
	}
	if (act == A_ABORT) {
		run_txn("Transaction aborted", "stainless-txn abort 2>&1");
	} else if (act == A_CLEAR) {
		run_txn("Safe mode cleared", "stainless-txn safe-mode clear 2>&1");
	} else if (act == A_RESTORE && nitems > 0) {
		char cmd[512] = "stainless-txn restore ";
		cat_quoted(cmd, sizeof cmd, ids[sel]);
		strncat(cmd, " 2>&1", sizeof cmd - strlen(cmd) - 1);
		run_txn("Snapshot restored", cmd);
	}
}

static void handle_normal_key(KeySym ks)
{
	switch (ks) {
	case XK_q: exit(0); break;
	case XK_Up: if (sel > 0) sel--; break;
	case XK_Down: if (sel + 1 < nitems) sel++; break;
	case XK_Home: sel = 0; break;
	case XK_End: sel = nitems > 0 ? nitems - 1 : 0; break;
	case XK_b: begin_input(A_BEGIN, "Label for the change you are about to make:"); break;
	case XK_c: begin_input(A_COMMIT, "Commit label (optional):"); break;
	case XK_a:
		snprintf(prompt, sizeof prompt, "Abort the pending transaction? (y/n)");
		confirm_action = A_ABORT;
		mode = MODE_CONFIRM;
		break;
	case XK_r:
		if (nitems > 0) {
			snprintf(prompt, sizeof prompt, "Restore %s? /home is not touched (y/n)", ids[sel]);
			confirm_action = A_RESTORE;
			mode = MODE_CONFIRM;
		} else snprintf(status_msg, sizeof status_msg, "No transaction selected");
		break;
	case XK_x:
		snprintf(prompt, sizeof prompt, "Clear safe mode and failed-boot count? (y/n)");
		confirm_action = A_CLEAR;
		mode = MODE_CONFIRM;
		break;
	case XK_s: reload_state(); break;
	default: break;
	}
}

static void handle_key(XKeyEvent *ev)
{
	char buf[32];
	KeySym ks = NoSymbol;
	int n = XLookupString(ev, buf, sizeof buf - 1, &ks, NULL);
	buf[n < 0 ? 0 : n] = '\0';
	if (mode == MODE_INPUT) {
		if (ks == XK_Escape) {
			mode = MODE_NORMAL;
			action = A_NONE;
			snprintf(status_msg, sizeof status_msg, "Cancelled");
		} else if (ks == XK_Return || ks == XK_KP_Enter) {
			process_input();
		} else if (ks == XK_BackSpace) {
			if (input_len > 0) input[--input_len] = '\0';
		} else {
			for (int i = 0; i < n && input_len + 1 < sizeof input; i++) {
				unsigned char c = (unsigned char)buf[i];
				if (c >= 32) input[input_len++] = (char)c;
			}
			input[input_len] = '\0';
		}
	} else if (mode == MODE_CONFIRM) {
		process_confirm(n > 0 ? buf[0] : (ks == XK_Return ? '\r' : 0));
	} else {
		handle_normal_key(ks);
	}
}

static void draw_max(int x, int y, XftColor *col, const char *s, int maxw)
{
	char tmp[2048];
	snprintf(tmp, sizeof tmp, "%s", s);
	XGlyphInfo ext;
	XftTextExtentsUtf8(dpy, font, (const FcChar8 *)tmp, (int)strlen(tmp), &ext);
	while (ext.width > maxw && strlen(tmp) > 1) {
		tmp[strlen(tmp) - 1] = '\0';
		XftTextExtentsUtf8(dpy, font, (const FcChar8 *)tmp, (int)strlen(tmp), &ext);
	}
	XftDrawStringUtf8(xdraw, col, font, x, y, (const FcChar8 *)tmp, (int)strlen(tmp));
}

static void draw_wrapped(int x, int *y, XftColor *col, const char *s, int maxw, int maxlines)
{
	int lines = 0;
	int maxcols = maxw / (cw > 0 ? cw : 8);
	if (maxcols < 10) maxcols = 10;
	char line[2048];
	while (*s && lines < maxlines) {
		int n = 0;
		while (*s && *s != '\n' && n < maxcols) line[n++] = *s++;
		if (*s == '\n') s++;
		line[n] = '\0';
		draw_max(x, *y, col, line, maxw);
		*y += ch + 2;
		lines++;
	}
}

static void render(void)
{
	XftDrawRect(xdraw, &col_bg, 0, 0, (unsigned)win_w, (unsigned)win_h);
	draw_max(14, 28, &col_bright, "Stainless Snapshots and Recovery", win_w - 28);

	int y = 28 + ch + 8;
	int status_lines = 2;
	draw_wrapped(14, &y, &col_fg, status_text, win_w - 28, status_lines);
	y += 4;
	draw_max(14, y, safe_mode_on ? &col_bright : &col_fg, status_msg, win_w - 28);
	y += ch + 12;

	draw_max(14, y, &col_dim, "Committed transactions", win_w - 28);
	y += ch + 6;
	int rows = 8;
	if (sel < scroll_top) scroll_top = sel;
	if (sel >= scroll_top + rows) scroll_top = sel - rows + 1;
	if (nitems == 0) {
		draw_max(22, y + ascent + 4, &col_dim, "(none)", win_w - 44);
		y += ch + 8;
	} else {
		for (int r = 0; r < rows && scroll_top + r < nitems; r++) {
			int idx = scroll_top + r;
			if (idx == sel)
				XftDrawRect(xdraw, &col_sel, 8, y, (unsigned)(win_w - 16), (unsigned)(ch + 6));
			draw_max(20, y + ascent + 3, idx == sel ? &col_bright : &col_fg,
			         items[idx], win_w - 40);
			y += ch + 6;
		}
		y += 8;
	}

	int footer_h = 2 * (ch + 4) + 10;
	int out_top = y;
	int out_bottom = win_h - footer_h;
	if (out_bottom > out_top + 20) {
		XftDrawRect(xdraw, &col_dim, 14, out_top, (unsigned)(win_w - 28), 1);
		int oy = out_top + ch + 2;
		draw_max(14, oy, &col_dim, "Output", win_w - 28);
		oy += ch + 4;
		char tmp[OUT_CAP];
		snprintf(tmp, sizeof tmp, "%s", out_text[0] ? out_text : "No output yet.");
		char *save = NULL;
		char *lines[128];
		int nl = 0;
		for (char *ln = strtok_r(tmp, "\n", &save); ln && nl < 128;
		     ln = strtok_r(NULL, "\n", &save)) lines[nl++] = ln;
		int fit = (out_bottom - oy) / (ch + 2);
		if (fit < 1) fit = 1;
		int start = nl > fit ? nl - fit : 0;
		for (int i = start; i < nl; i++) {
			draw_max(14, oy, &col_fg, lines[i], win_w - 28);
			oy += ch + 2;
		}
	}

	int fy = win_h - footer_h + ch + 2;
	if (mode == MODE_INPUT) {
		char line[900];
		snprintf(line, sizeof line, "%s %s_", prompt, input);
		draw_wrapped(14, &fy, &col_bright, line, win_w - 28, 2);
	} else if (mode == MODE_CONFIRM) {
		draw_max(14, fy, &col_bright, prompt, win_w - 28);
		draw_max(14, fy + ch + 4, &col_dim, "Press y to confirm, n or Esc to cancel", win_w - 28);
	} else {
		draw_max(14, fy, &col_dim,
		         "b begin change  c commit  a abort pending  r restore selected",
		         win_w - 28);
		draw_max(14, fy + ch + 4, &col_dim,
		         "x clear safe mode  s refresh  Up/Down select  q quit",
		         win_w - 28);
	}
}

int main(void)
{
	setlocale(LC_CTYPE, "");
	dpy = XOpenDisplay(NULL);
	if (!dpy) {
		fprintf(stderr, "stainless-snapshots: cannot open display\n");
		return 1;
	}
	scr = DefaultScreen(dpy);
	visual = DefaultVisual(dpy, scr);
	cmap = DefaultColormap(dpy, scr);
	XftColorAllocName(dpy, visual, cmap, "#cfdde5", &col_fg);
	XftColorAllocName(dpy, visual, cmap, "#0e1a21", &col_bg);
	XftColorAllocName(dpy, visual, cmap, "#e8f0f5", &col_bright);
	XftColorAllocName(dpy, visual, cmap, "#1f6f8b", &col_sel);
	XftColorAllocName(dpy, visual, cmap, "#7f97a5", &col_dim);
	font = XftFontOpenName(dpy, scr, "DejaVu Sans Mono:size=11");
	if (!font) font = XftFontOpenName(dpy, scr, "monospace:size=11");
	if (!font) {
		fprintf(stderr, "stainless-snapshots: no usable font\n");
		return 1;
	}
	cw = font->max_advance_width > 0 ? font->max_advance_width : 8;
	ascent = font->ascent;
	ch = font->ascent + font->descent;
	if (ch <= 0) ch = 16;

	reload_state();
	snprintf(out_text, sizeof out_text, "Snapshots live in /stainless/snapshots; /home is never rolled back.");

	win = XCreateSimpleWindow(dpy, RootWindow(dpy, scr), 0, 0,
	                          (unsigned)win_w, (unsigned)win_h, 0, 0, 0);
	XStoreName(dpy, win, "Stainless Snapshots and Recovery");
	XClassHint hint;
	hint.res_name = (char *)"stainless-snapshots";
	hint.res_class = (char *)"StainlessSnapshots";
	XSetClassHint(dpy, win, &hint);
	wm_delete = (int)XInternAtom(dpy, "WM_DELETE_WINDOW", False);
	XSetWMProtocols(dpy, win, &wm_delete, 1);
	XSelectInput(dpy, win, ExposureMask | KeyPressMask |
	                       StructureNotifyMask | FocusChangeMask);
	xdraw = XftDrawCreate(dpy, win, visual, cmap);
	XMapWindow(dpy, win);
	render();

	for (;;) {
		XEvent ev;
		XNextEvent(dpy, &ev);
		switch (ev.type) {
		case Expose:
			if (ev.xexpose.count == 0) render();
			break;
		case ConfigureNotify:
			if (ev.xconfigure.width != win_w || ev.xconfigure.height != win_h) {
				win_w = ev.xconfigure.width;
				win_h = ev.xconfigure.height;
				render();
			}
			break;
		case KeyPress:
			handle_key(&ev.xkey);
			render();
			break;
		case ClientMessage:
			if ((int)ev.xclient.data.l[0] == wm_delete) return 0;
			break;
		default:
			break;
		}
	}
}
