/* Stainless Linux · GLX client probe (T-P1-16).
 * Runs under the GLX/DRI-disabled dummy Xorg to prove a GLX-capable client
 * starts cleanly, resolves libGL via dlopen and observes the expected absence
 * of the GLX extension. No GL link dependency: libGL is loaded at runtime.
 */
#define _GNU_SOURCE
#include <X11/Xlib.h>
#include <dlfcn.h>
#include <stdio.h>

typedef int (*glx_query_fn)(Display *, int *, int *);

int main(void)
{
    Display *d = XOpenDisplay(NULL);
    if (!d) {
        printf("glxprobe display=unavailable\n");
        return 2;
    }

    void *h = dlopen("libGL.so.1", RTLD_LAZY);
    printf("glxprobe display=ok libgl=%s", h ? "loaded" : "missing");

    int present = 0;
    int major = 0, minor = 0;
    if (h) {
        glx_query_fn q = (glx_query_fn)dlsym(h, "glXQueryExtension");
        if (q) present = q(d, &major, &minor);
        printf(" glx=%s", present ? "present" : "absent");
        if (present) printf(" version=%d.%d", major, minor);
    } else {
        printf(" glx=unknown");
    }
    printf("\n");

    if (h && present) {
        void *choose = dlsym(h, "glXChooseVisual");
        printf("glxprobe client=glXChooseVisual symbol=%s\n", choose ? "resolved" : "missing");
    }
    if (h) dlclose(h);
    XCloseDisplay(d);
    return 0;
}
