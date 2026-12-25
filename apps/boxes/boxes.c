/* Stainless Boxes — graphical front end for stainless-store (X11 + Xft).
 * Lists installed boxes and performs install, update, put-away, remove,
 * verify, restore and update-mode operations by calling the same
 * stainless-store engine as the command line. No extra packages.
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

static char items[MAX_ITEMS][MAX_LINE];
static char names[MAX_ITEMS][128];
static int nitems = 0, sel = 0, scroll_top = 0;

static char out_text[OUT_CAP];
static char status_msg[256] = "Loading...";

enum { MODE_NORMAL, MODE_INPUT, MODE_CONFIRM };
enum { A_NONE, A_INSTALL, A_INSTALL_DEPS, A_UPDATE, A_UPDATE_DEPS,
       A_VERIFY, A_RESTORE, A_MODE, A_PUTAWAY, A_REMOVE };

static int mode = MODE_NORMAL;
static int action = A_NONE;
static int confirm_action = A_NONE;
static int pending_kind = 0;
static char prompt[256];
static char input[512];
static size_t input_len = 0;
static char pending_artifact[512];
static char pending_name[128];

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

static void extract_box_name(const char *line, char *name, size_t cap)
{
	name[0] = '\0';
	const char *p = strstr(line, "box=");
	if (!p) return;
	p += 4;
	size_t i = 0;
	while (*p && *p != ' ' && *p != '\t' && i + 1 < cap) name[i++] = *p++;
	name[i] = '\0';
}

static void reload_boxes(void)
{
	char raw[OUT_CAP];
	int rc = 0;
	run_capture("stainless-store list 2>&1", raw, sizeof raw, &rc);
	nitems = 0;
	sel = 0;
	scroll_top = 0;
	if (rc != 0) {
		snprintf(out_text, sizeof out_text, "%s", raw);
		snprintf(status_msg, sizeof status_msg, "stainless-store list failed");
		return;
	}
	char *save = NULL;
	for (char *line = strtok_r(raw, "\n", &save); line && nitems < MAX_ITEMS;
	     line = strtok_r(NULL, "\n", &save)) {
		char nm[128];
		extract_box_name(line, nm, sizeof nm);
		if (!nm[0]) continue;
		snprintf(items[nitems], sizeof items[nitems], "%s", line);
		snprintf(names[nitems], sizeof names[nitems], "%s", nm);
		nitems++;
	}
	if (nitems == 0)
		snprintf(status_msg, sizeof status_msg, "No boxes installed (press i to install)");
	else
		snprintf(status_msg, sizeof status_msg, "%d box%s installed", nitems, nitems == 1 ? "" : "es");
}

static void set_output(const char *text, const char *fallback)
{
	snprintf(out_text, sizeof out_text, "%s", text[0] ? text : fallback);
}

static void append_deps(char *cmd, size_t cap, const char *deps)
{
	char buf[512];
	snprintf(buf, sizeof buf, "%s", deps);
	char *save = NULL;
	for (char *tok = strtok_r(buf, ",", &save); tok; tok = strtok_r(NULL, ",", &save)) {
		while (*tok == ' ' || *tok == '\t') tok++;
		size_t l = strlen(tok);
		while (l > 0 && (tok[l - 1] == ' ' || tok[l - 1] == '\t')) tok[--l] = '\0';
		if (!*tok) continue;
		strncat(cmd, " ", cap - strlen(cmd) - 1);
		cat_quoted(cmd, cap, tok);
	}
}

static void do_install(const char *artifact, const char *deps)
{
	char cmd[2048];
	snprintf(cmd, sizeof cmd, "stainless-store install");
	strncat(cmd, " ", sizeof cmd - strlen(cmd) - 1);
	cat_quoted(cmd, sizeof cmd, artifact);
	append_deps(cmd, sizeof cmd, deps);
	char raw[OUT_CAP];
	int rc = 0;
	run_capture(cmd, raw, sizeof raw, &rc);
	reload_boxes();
	set_output(raw, rc == 0 ? "installed" : "install failed");
	snprintf(status_msg, sizeof status_msg, "%s", rc == 0 ? "Installed" : "Install failed");
}

static void do_update(const char *box, const char *artifact, const char *deps)
{
	char cmd[2048];
	snprintf(cmd, sizeof cmd, "stainless-store update");
	strncat(cmd, " ", sizeof cmd - strlen(cmd) - 1);
	cat_quoted(cmd, sizeof cmd, box);
	strncat(cmd, " ", sizeof cmd - strlen(cmd) - 1);
	cat_quoted(cmd, sizeof cmd, artifact);
	append_deps(cmd, sizeof cmd, deps);
	char raw[OUT_CAP];
	int rc = 0;
	run_capture(cmd, raw, sizeof raw, &rc);
	reload_boxes();
	set_output(raw, rc == 0 ? "updated" : "update failed");
	snprintf(status_msg, sizeof status_msg, "%s", rc == 0 ? "Updated" : "Update failed");
}

static void run_simple(const char *verb, const char *cmd_fmt, const char *arg)
{
	char cmd[2048];
	char q[1024];
	q[0] = '\0';
	if (arg) cat_quoted(q, sizeof q, arg);
	snprintf(cmd, sizeof cmd, cmd_fmt, q);
	char raw[OUT_CAP];
	int rc = 0;
	run_capture(cmd, raw, sizeof raw, &rc);
	reload_boxes();
	set_output(raw, rc == 0 ? "done" : "command failed");
	snprintf(status_msg, sizeof status_msg, "%s", rc == 0 ? verb : "Command failed");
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
	if (act == A_INSTALL || act == A_UPDATE) {
		if (!val[0]) {
			snprintf(status_msg, sizeof status_msg, "Cancelled");
			return;
		}
		snprintf(pending_artifact, sizeof pending_artifact, "%s", val);
		if (act == A_UPDATE && nitems > 0)
			snprintf(pending_name, sizeof pending_name, "%s", names[sel]);
		pending_kind = (act == A_INSTALL) ? 1 : 2;
		begin_input((act == A_INSTALL) ? A_INSTALL_DEPS : A_UPDATE_DEPS,
		            "Dependency artifacts (comma-separated, optional):");
		return;
	}
	if (act == A_INSTALL_DEPS) {
		do_install(pending_artifact, val);
		pending_kind = 0;
		return;
	}
	if (act == A_UPDATE_DEPS) {
		do_update(pending_name, pending_artifact, val);
		pending_kind = 0;
		return;
	}
	if (act == A_VERIFY) {
		if (!val[0]) { snprintf(status_msg, sizeof status_msg, "Cancelled"); return; }
		run_simple("Bundle verified", "stainless-store verify %s 2>&1", val);
		return;
	}
	if (act == A_RESTORE) {
		if (!val[0]) { snprintf(status_msg, sizeof status_msg, "Cancelled"); return; }
		run_simple("Bundle restored", "stainless-store restore %s 2>&1", val);
		return;
	}
	if (act == A_MODE) {
		if (strcmp(val, "manual") != 0 && strcmp(val, "automatic") != 0) {
			snprintf(status_msg, sizeof status_msg, "Mode must be manual or automatic");
			return;
		}
		run_simple("Update mode set", "stainless-store updates mode %s 2>&1", val);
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
	if (act == A_PUTAWAY && nitems > 0)
		run_simple("Put away", "stainless-store put-away %s 2>&1", names[sel]);
	else if (act == A_REMOVE && nitems > 0)
		run_simple("Removed", "stainless-store remove %s 2>&1", names[sel]);
}

static void handle_normal_key(KeySym ks, const char *txt)
{
	(void)txt;
	switch (ks) {
	case XK_q: exit(0); break;
	case XK_Up: if (sel > 0) sel--; break;
	case XK_Down: if (sel + 1 < nitems) sel++; break;
	case XK_Home: sel = 0; break;
	case XK_End: sel = nitems > 0 ? nitems - 1 : 0; break;
	case XK_i: begin_input(A_INSTALL, "Artifact path (.deb, .AppImage or .flatpak):"); break;
	case XK_u:
		if (nitems > 0) begin_input(A_UPDATE, "New artifact path for selected box:");
		else snprintf(status_msg, sizeof status_msg, "No box selected");
		break;
	case XK_p:
		if (nitems > 0) {
			snprintf(prompt, sizeof prompt, "Put away %s? (y/n)", names[sel]);
			confirm_action = A_PUTAWAY;
			mode = MODE_CONFIRM;
		} else snprintf(status_msg, sizeof status_msg, "No box selected");
		break;
	case XK_x:
		if (nitems > 0) {
			snprintf(prompt, sizeof prompt, "Remove %s? shared deps stay if used (y/n)", names[sel]);
			confirm_action = A_REMOVE;
			mode = MODE_CONFIRM;
		} else snprintf(status_msg, sizeof status_msg, "No box selected");
		break;
	case XK_v: begin_input(A_VERIFY, "Bundle path to verify:"); break;
	case XK_r: begin_input(A_RESTORE, "Bundle path to restore:"); break;
	case XK_d: run_simple("Dependencies listed", "stainless-store deps 2>&1", NULL); break;
	case XK_s:
		if (nitems > 0) run_simple("Box status shown", "stainless-store status %s 2>&1", names[sel]);
		else snprintf(status_msg, sizeof status_msg, "No box selected");
		break;
	case XK_m: begin_input(A_MODE, "Update mode (manual or automatic):"); break;
	case XK_a: run_simple("Applied pending bundles", "stainless-store updates auto 2>&1", NULL); break;
	case XK_l: reload_boxes(); break;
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
			pending_kind = 0;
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
		handle_normal_key(ks, buf);
	}
}

static void draw_max(int x, int y, XftColor *col, const char *s, int maxw)
{
	char tmp[1024];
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
	char line[1024];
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
	draw_max(14, 28, &col_bright, "Stainless Boxes", win_w - 28);
	draw_max(14, 28 + ch + 4, &col_fg, status_msg, win_w - 28);

	int y = 28 + (ch + 4) * 2 + 16;
	draw_max(14, y, &col_dim, "Installed boxes", win_w - 28);
	y += ch + 6;

	int rows = 10;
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
		char line[800];
		snprintf(line, sizeof line, "%s %s_", prompt, input);
		draw_wrapped(14, &fy, &col_bright, line, win_w - 28, 2);
	} else if (mode == MODE_CONFIRM) {
		draw_max(14, fy, &col_bright, prompt, win_w - 28);
		draw_max(14, fy + ch + 4, &col_dim, "Press y to confirm, n or Esc to cancel", win_w - 28);
	} else {
		draw_max(14, fy, &col_dim,
		         "i install  u update  p put-away  x remove  v verify  r restore",
		         win_w - 28);
		draw_max(14, fy + ch + 4, &col_dim,
		         "d deps  s status  m update mode  a apply updates  l refresh  Up/Down select  q quit",
		         win_w - 28);
	}
}

int main(void)
{
	setlocale(LC_CTYPE, "");
	dpy = XOpenDisplay(NULL);
	if (!dpy) {
		fprintf(stderr, "stainless-boxes: cannot open display\n");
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
		fprintf(stderr, "stainless-boxes: no usable font\n");
		return 1;
	}
	cw = font->max_advance_width > 0 ? font->max_advance_width : 8;
	ascent = font->ascent;
	ch = font->ascent + font->descent;
	if (ch <= 0) ch = 16;

	reload_boxes();
	snprintf(out_text, sizeof out_text, "Boxes are stored under /stainless/appdata/store.");

	win = XCreateSimpleWindow(dpy, RootWindow(dpy, scr), 0, 0,
	                          (unsigned)win_w, (unsigned)win_h, 0, 0, 0);
	XStoreName(dpy, win, "Stainless Boxes");
	XClassHint hint;
	hint.res_name = (char *)"stainless-boxes";
	hint.res_class = (char *)"StainlessBoxes";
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
