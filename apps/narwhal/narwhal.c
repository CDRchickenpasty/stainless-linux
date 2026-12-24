/* Narwhal — Stainless Linux file explorer (initial implementation, X11 + Xft).
 * Dolphin is the design reference: a path bar, a sorted list with directories
 * first, keyboard and mouse navigation. Splits/previews/tabs come later.
 */
#define _GNU_SOURCE
#include <X11/Xlib.h>
#include <X11/Xft/Xft.h>
#include <X11/Xutil.h>
#include <X11/keysym.h>
#include <X11/Xatom.h>
#include <dirent.h>
#include <sys/stat.h>
#include <limits.h>
#include <unistd.h>
#include <locale.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <time.h>

typedef struct {
	char *name;
	int is_dir;
	long long size;
} Entry;

static Display *dpy;
static int scr;
static Window win;
static XftDraw *xdraw;
static XftFont *font;
static XftColor col_fg, col_bg, col_bar, col_sel, col_dim;
static Visual *visual;
static Colormap cmap;

static char cwd[PATH_MAX];
static Entry *entries = NULL;
static int nentries = 0;
static int sel = 0;
static int scroll_top = 0;
static int win_w = 760, win_h = 480;
static int cw = 8, ch = 16, ascent = 12;
static int bar_h = 0, row_h = 0, list_rows = 0;
static int show_hidden = 0;
static int wm_delete;
static Time last_click_time = 0;
static int last_click_row = -1;

static void entry_free_all(void)
{
	for (int i = 0; i < nentries; i++) free(entries[i].name);
	free(entries);
	entries = NULL;
	nentries = 0;
}

static int entry_cmp(const void *pa, const void *pb)
{
	const Entry *a = pa, *b = pb;
	if (a->is_dir != b->is_dir) return b->is_dir - a->is_dir;
	return strcasecmp(a->name, b->name);
}

static void load_dir(const char *path)
{
	char resolved[PATH_MAX];
	if (!realpath(path, resolved)) {
		fprintf(stderr, "narwhal: cannot resolve %s\n", path);
		if (cwd[0] == 0) exit(1);
		return;
	}
	DIR *d = opendir(resolved);
	if (!d) {
		fprintf(stderr, "narwhal: cannot open %s\n", resolved);
		if (cwd[0] == 0) exit(1);
		return;
	}
	entry_free_all();
	int cap = 64;
	entries = malloc(sizeof(Entry) * (size_t)cap);
	struct dirent *de;
	while ((de = readdir(d))) {
		if (strcmp(de->d_name, ".") == 0) continue;
		if (de->d_name[0] == '.' && strcmp(de->d_name, "..") != 0 && !show_hidden) continue;
		if (nentries >= cap) {
			cap *= 2;
			entries = realloc(entries, sizeof(Entry) * (size_t)cap);
		}
		char full[PATH_MAX];
		snprintf(full, sizeof full, "%s/%s", resolved, de->d_name);
		struct stat st;
		int is_dir = 0;
		long long size = 0;
		if (lstat(full, &st) == 0) {
			is_dir = S_ISDIR(st.st_mode);
			size = (long long)st.st_size;
		}
		entries[nentries].name = strdup(de->d_name);
		entries[nentries].is_dir = is_dir;
		entries[nentries].size = size;
		nentries++;
	}
	closedir(d);
	qsort(entries, (size_t)nentries, sizeof(Entry), entry_cmp);
	snprintf(cwd, sizeof cwd, "%s", resolved);
	sel = 0;
	scroll_top = 0;
	if (win) {
		char title[PATH_MAX + 32];
		snprintf(title, sizeof title, "Narwhal \xe2\x80\x94 %s", cwd);
		XStoreName(dpy, win, title);
	}
}

static void activate(int idx)
{
	if (idx < 0 || idx >= nentries) return;
	if (!entries[idx].is_dir) return;
	char next[PATH_MAX];
	if (strcmp(entries[idx].name, "..") == 0) {
		char parent[PATH_MAX];
		snprintf(parent, sizeof parent, "%s", cwd);
		char *slash = strrchr(parent, '/');
		if (!slash) return;
		if (slash == parent) parent[1] = 0;
		else *slash = 0;
		snprintf(next, sizeof next, "%s", parent);
	} else {
		snprintf(next, sizeof next, "%s/%s", cwd, entries[idx].name);
	}
	load_dir(next);
}

static int entry_row_height(void) { return ch + 4; }

static void clamp_scroll(void)
{
	row_h = entry_row_height();
	list_rows = (win_h - bar_h) / row_h;
	if (list_rows < 1) list_rows = 1;
	if (sel < scroll_top) scroll_top = sel;
	if (sel >= scroll_top + list_rows) scroll_top = sel - list_rows + 1;
	if (scroll_top > nentries - list_rows) scroll_top = nentries - list_rows;
	if (scroll_top < 0) scroll_top = 0;
}

static void format_size(long long size, char *out, size_t outlen)
{
	if (size < 1024) snprintf(out, outlen, "%lld B", size);
	else if (size < 1024LL * 1024) snprintf(out, outlen, "%.1f KiB", size / 1024.0);
	else if (size < 1024LL * 1024 * 1024) snprintf(out, outlen, "%.1f MiB", size / (1024.0 * 1024.0));
	else snprintf(out, outlen, "%.2f GiB", size / (1024.0 * 1024.0 * 1024.0));
}

static void render(void)
{
	clamp_scroll();
	XftDrawRect(xdraw, &col_bg, 0, 0, win_w, win_h);
	XftDrawRect(xdraw, &col_bar, 0, 0, win_w, bar_h);

	XRectangle clip = { 0, 0, (unsigned short)win_w, (unsigned short)bar_h };
	XftDrawSetClipRectangles(xdraw, 0, 0, &clip, 1);
	XftDrawStringUtf8(xdraw, &col_fg, font, 10, ascent + 4,
	                  (const FcChar8 *)cwd, (int)strlen(cwd));
	XftDrawSetClip(xdraw, None);

	for (int r = 0; r < list_rows; r++) {
		int idx = scroll_top + r;
		if (idx >= nentries) break;
		int y = bar_h + r * row_h;
		if (idx == sel) XftDrawRect(xdraw, &col_sel, 0, y, win_w, row_h);
		XftColor *c = (idx == sel) ? &col_fg : (entries[idx].is_dir ? &col_fg : &col_fg);
		char line[PATH_MAX + 64];
		snprintf(line, sizeof line, "%s %s", entries[idx].is_dir ? "[D]" : "   ", entries[idx].name);
		int ty = y + ascent + 2;
		XRectangle rclip = { 0, (short)y, (unsigned short)win_w, (unsigned short)row_h };
		XftDrawSetClipRectangles(xdraw, 0, 0, &rclip, 1);
		XftDrawStringUtf8(xdraw, c, font, 10, ty, (const FcChar8 *)line, (int)strlen(line));
		XftDrawSetClip(xdraw, None);
		if (!entries[idx].is_dir) {
			char sz[32];
			format_size(entries[idx].size, sz, sizeof sz);
			int w = (int)strlen(sz) * cw;
			XftDrawStringUtf8(xdraw, &col_dim, font, win_w - w - 10, ty,
			                  (const FcChar8 *)sz, (int)strlen(sz));
		}
	}
	char foot[128];
	snprintf(foot, sizeof foot, "%d items  |  Enter open  Backspace up  . hidden  F5 refresh  q quit",
	         nentries);
	XftDrawStringUtf8(xdraw, &col_dim, font, 10, win_h - 6, (const FcChar8 *)foot, (int)strlen(foot));
	XFlush(dpy);
}

static void handle_key(XKeyEvent *ev)
{
	char buf[16];
	KeySym ks = NoSymbol;
	XLookupString(ev, buf, sizeof buf - 1, &ks, NULL);
	int page = list_rows > 1 ? list_rows - 1 : 1;
	switch (ks) {
	case XK_Down: if (sel < nentries - 1) sel++; break;
	case XK_Up: if (sel > 0) sel--; break;
	case XK_Next: sel += page; if (sel > nentries - 1) sel = nentries - 1; break;
	case XK_Prior: sel -= page; if (sel < 0) sel = 0; break;
	case XK_Home: sel = 0; break;
	case XK_End: sel = nentries > 0 ? nentries - 1 : 0; break;
	case XK_Return:
	case XK_KP_Enter: activate(sel); break;
	case XK_BackSpace: {
		char parent[PATH_MAX];
		snprintf(parent, sizeof parent, "%s", cwd);
		char *slash = strrchr(parent, '/');
		if (slash && slash != parent) { *slash = 0; load_dir(parent); }
		else if (slash == parent) load_dir("/");
	} break;
	case XK_F5: load_dir(cwd); break;
	case XK_period:
		show_hidden = !show_hidden;
		load_dir(cwd);
		break;
	case XK_q: exit(0); break;
	default: break;
	}
	if (sel < 0) sel = 0;
	if (sel >= nentries) sel = nentries > 0 ? nentries - 1 : 0;
	render();
}

static void handle_button(XButtonEvent *ev)
{
	int row = (ev->y - bar_h) / entry_row_height();
	if (ev->button == Button4) {
		scroll_top -= 3; if (scroll_top < 0) scroll_top = 0;
	} else if (ev->button == Button5) {
		scroll_top += 3;
	} else if (ev->button == Button1) {
		int idx = scroll_top + row;
		if (row >= 0 && idx >= 0 && idx < nentries) {
			int dbl = (idx == last_click_row && ev->time - last_click_time < 400);
			sel = idx;
			last_click_time = ev->time;
			last_click_row = idx;
			if (dbl) activate(idx);
		}
	}
	render();
}

int main(int argc, char **argv)
{
	setlocale(LC_CTYPE, "");
	dpy = XOpenDisplay(NULL);
	if (!dpy) { fprintf(stderr, "narwhal: cannot open display\n"); return 1; }
	scr = DefaultScreen(dpy);
	visual = DefaultVisual(dpy, scr);
	cmap = DefaultColormap(dpy, scr);
	XftColorAllocName(dpy, visual, cmap, "#cfdde5", &col_fg);
	XftColorAllocName(dpy, visual, cmap, "#0e1a21", &col_bg);
	XftColorAllocName(dpy, visual, cmap, "#16303c", &col_bar);
	XftColorAllocName(dpy, visual, cmap, "#1f6f8b", &col_sel);
	XftColorAllocName(dpy, visual, cmap, "#7f97a5", &col_dim);
	font = XftFontOpenName(dpy, scr, "DejaVu Sans Mono:size=10");
	if (!font) font = XftFontOpenName(dpy, scr, "monospace:size=10");
	if (!font) { fprintf(stderr, "narwhal: no usable font\n"); return 1; }
	cw = font->max_advance_width > 0 ? font->max_advance_width : 8;
	ascent = font->ascent;
	ch = font->ascent + font->descent;
	if (ch <= 0) ch = 16;
	bar_h = ch + 10;
	row_h = entry_row_height();

	load_dir(argc > 1 ? argv[1] : ".");

	win = XCreateSimpleWindow(dpy, RootWindow(dpy, scr), 0, 0,
	                          (unsigned)win_w, (unsigned)win_h, 0, 0, 0);
	char title[PATH_MAX + 32];
	snprintf(title, sizeof title, "Narwhal \xe2\x80\x94 %s", cwd);
	XStoreName(dpy, win, title);
	XClassHint hint;
	hint.res_name = (char *)"narwhal";
	hint.res_class = (char *)"Narwhal";
	XSetClassHint(dpy, win, &hint);
	wm_delete = (int)XInternAtom(dpy, "WM_DELETE_WINDOW", False);
	XSetWMProtocols(dpy, win, &wm_delete, 1);
	XSelectInput(dpy, win, ExposureMask | KeyPressMask | ButtonPressMask |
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
		case KeyPress: handle_key(&ev.xkey); break;
		case ButtonPress: handle_button(&ev.xbutton); break;
		case ClientMessage:
			if ((int)ev.xclient.data.l[0] == wm_delete) {
				entry_free_all();
				return 0;
			}
			break;
		default: break;
		}
	}
}
