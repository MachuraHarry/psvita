/*
 * kleiner X11-Wächter für laufende Spiele:
 * Eine immer oben liegende Touch-Schaltfläche (oben rechts) sowie F12/Esc
 * beenden das Spiel, auch wenn es den Bildschirm vollständig einnimmt.
 * Läuft als 32-Bit-Binary über ~/vita/rt32/run32, damit es dieselben libs
 * wie das Spiel benutzt. Das Argument ist die PID des Spiels.
 */
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/select.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

static void color(Display *d, int screen, const char *name, unsigned long *out) {
	XColor exact, closest;
	if (!XAllocNamedColor(d, DefaultColormap(d, screen), name, &exact, &closest)) *out = WhitePixel(d, screen);
	else *out = exact.pixel;
}

static void paint(Display *d, Window w, GC gc, int size, unsigned long bg, unsigned long fg) {
	XSetWindowBackground(d, w, bg);
	XClearWindow(d, w);
	XSetForeground(d, gc, fg);
	XSetLineAttributes(d, gc, 6, LineSolid, CapRound, JoinRound);
	XDrawLine(d, w, gc, 21, 21, size - 21, size - 21);
	XDrawLine(d, w, gc, size - 21, 21, 21, size - 21);
	XSetLineAttributes(d, gc, 2, LineSolid, CapRound, JoinRound);
	XDrawRectangle(d, w, gc, 5, 5, size - 11, size - 11);
	XFlush(d);
}

int main(int argc, char **argv) {
	if (argc != 2) { fprintf(stderr, "[guard] Nutzung: vita-guard <spiel-pid>\n"); return 2; }
	pid_t game = (pid_t)atoi(argv[1]);
	if (game <= 1) { fprintf(stderr, "[guard] keine gültige Spiel-PID\n"); return 2; }

	Display *d = XOpenDisplay(NULL);
	if (!d) { fprintf(stderr, "[guard] kein X-Display: %s\n", getenv("DISPLAY") ? getenv("DISPLAY") : "(unset)"); return 3; }
	const int screen = DefaultScreen(d), size = 78, margin = 16;
	const int sw = DisplayWidth(d, screen), sh = DisplayHeight(d, screen);
	Window root = DefaultRootWindow(d);
	/* VITA_ROTATE=left|right (session.sh): X bleibt ungedreht (Hochformat), das Spiel dreht sein Bild selbst --
	 * "oben rechts" im Querformat ist dann oben links (left) bzw. unten rechts (right) des Hochformat-Bildschirms */
	const char *rot = getenv("VITA_ROTATE");
	int gx = sw - size - margin, gy = margin;
	if (rot && !strcmp(rot, "left")) { gx = margin; gy = margin; }
	else if (rot && !strcmp(rot, "right")) { gx = sw - size - margin; gy = sh - size - margin; }

	XSetWindowAttributes wa;
	memset(&wa, 0, sizeof wa);
	wa.override_redirect = True;                 /* Fenster manager lässt uns oben */
	wa.backing_store = WhenMapped;
	wa.event_mask = ButtonPressMask | ExposureMask;
	Window w = XCreateWindow(d, root, gx, gy, size, size, 0,
	                         CopyFromParent, InputOutput, CopyFromParent,
	                         CWOverrideRedirect | CWBackingStore | CWEventMask, &wa);
	unsigned long bg, fg;
	color(d, screen, "#a4262c", &bg);
	color(d, screen, "#ffffff", &fg);
	GC gc = XCreateGC(d, w, 0, NULL);
	XMapWindow(d, w);
	XRaiseWindow(d, w);
	paint(d, w, gc, size, bg, fg);
	fprintf(stderr, "[guard] Fenster %lu bei %d,%d (%dx%d), Spiel %d\n", (unsigned long)w,
	        gx, gy, size, size, (int)game);

	/* F12 und Escape greifen auch, wenn das Spiel Tastaturfokus hat. */
	KeyCode f12 = XKeysymToKeycode(d, XK_F12), esc = XKeysymToKeycode(d, XK_Escape);
	if (f12) XGrabKey(d, f12, 0, root, True, GrabModeAsync, GrabModeAsync);
	if (esc) XGrabKey(d, esc, 0, root, True, GrabModeAsync, GrabModeAsync);
	fprintf(stderr, "[guard] Tasten F12=%d Esc=%d\n", f12, esc);

	int fd = ConnectionNumber(d), quit = 0;
	struct timeval tv;
	for (;;) {
		if (kill(game, 0) != 0) break;            /* Spiel ist von selbst beendet */
		fd_set fds;
		FD_ZERO(&fds); FD_SET(fd, &fds);
		tv.tv_sec = 0; tv.tv_usec = 200000;
		if (select(fd + 1, &fds, NULL, NULL, &tv) > 0) {
			while (XPending(d)) {
				XEvent e; XNextEvent(d, &e);
				if (e.type == ButtonPress && e.xbutton.window == w) quit = 1;
				else if (e.type == KeyPress && f12 && e.xkey.keycode == f12) quit = 1;
				else if (e.type == KeyPress && esc && e.xkey.keycode == esc) quit = 1;
				else if (e.type == Expose && e.xexpose.window == w) paint(d, w, gc, size, bg, fg);
			}
		}
		XRaiseWindow(d, w); XFlush(d);           /* Spiel kann sich nach oben legen (ohne Flush blieb der Auftrag im Puffer, bis zufällig ein Ereignis kam) */
		if (quit) break;
	}

	if (quit) {
		fprintf(stderr, "[guard] Spiel %d wird beendet\n", (int)game);
		kill(game, SIGTERM);
		for (int i = 0; i < 30 && kill(game, 0) == 0; i++) usleep(100000);
		if (kill(game, 0) == 0) kill(game, SIGKILL);
	}
	XFreeGC(d, gc);
	XDestroyWindow(d, w);
	XCloseDisplay(d);
	return 0;
}
