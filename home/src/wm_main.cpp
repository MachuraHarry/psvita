// phoenix-wm: der Fenstermanager der Phoenix-Konsole (statt xfwm4 in der Phoenix-Sitzung).
//
//   phoenix-wm                 als Fenstermanager der Sitzung (scripts/tablet/phoenix-session)
//   phoenix-wm --hold 1|0      "Halten" an/aus (Root-Property _PHOENIX_HOLD) und sofort enden
//
// Jede Anwendung (Dashboard, Spiel) ist ein Vollbildfenster ohne Rahmen: Größe und Lage stehen fest, *bevor* das Fenster
// zum ersten Mal sichtbar wird -- es gibt kein kurzes Fenster in Zwischengröße. Anwendungen dürfen sich nicht selbst
// umstapeln; die Reihenfolge bestimmt nur dieses Programm:
//   - Halten aus: die neueste Anwendung oben, darüber nur die override-redirect-Fenster (Vorhang phoenix-curtain, Toasts
//     von phoenix-notify), die dabei wieder nach oben kommen.
//   - Halten an (Spielstart, Rückkehr zum Dashboard): neue und vorhandene Anwendungen liegen ganz unten, unter dem
//     Vorhang. Das Spielfenster entsteht unsichtbar; der Vorhang nimmt "Halten" weg, wenn er geht.
// Früher legte xfwm4 das neue Spielfenster über alles, und der Vorhang holte sich alle 50 ms wieder nach oben -- dazwischen
// sah man das Fenster aufblitzen.
// EWMH, soweit Qt und SDL3 es brauchen: _NET_SUPPORTING_WM_CHECK, _NET_SUPPORTED, _NET_WM_STATE(_FULLSCREEN) (immer
// gesetzt), _NET_ACTIVE_WINDOW, _NET_CLIENT_LIST. Der Tastaturfokus geht an die neueste Anwendung.
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <algorithm>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <vector>

static Display *dpy;
static Window root, check;
static int sw, sh;
static bool hold;
static std::vector<Window> apps;   // verwaltete Fenster, in der Reihenfolge des Erscheinens (das letzte ist das neueste)

enum { WM_STATE, NET_SUPPORTED, NET_CHECK, NET_WM_NAME, UTF8, NET_STATE, NET_FULLSCREEN, NET_ACTIVE, NET_CLIENTS, PHOENIX_HOLD, NATOMS };
static Atom A[NATOMS];
static const char *const ATOM_NAMES[NATOMS] = { "WM_STATE", "_NET_SUPPORTED", "_NET_SUPPORTING_WM_CHECK", "_NET_WM_NAME", "UTF8_STRING",
	"_NET_WM_STATE", "_NET_WM_STATE_FULLSCREEN", "_NET_ACTIVE_WINDOW", "_NET_CLIENT_LIST", "_PHOENIX_HOLD" };

static void log(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void log(const char *fmt, ...) {
	char t[16]; time_t now = time(nullptr); strftime(t, sizeof t, "%H:%M:%S", localtime(&now));
	fprintf(stderr, "[%s] phoenix-wm: ", t);
	va_list ap; va_start(ap, fmt); vfprintf(stderr, fmt, ap); va_end(ap);
	fputc('\n', stderr);
}

static int another_wm(Display *, XErrorEvent *) { fprintf(stderr, "phoenix-wm: es läuft schon ein Fenstermanager\n"); exit(1); }
static int ignore_errors(Display *, XErrorEvent *) { return 0; }   // (Fenster, die zwischendurch verschwunden sind)

static bool managed(Window w) { return std::find(apps.begin(), apps.end(), w) != apps.end(); }

static bool read_hold() {
	Atom type; int fmt; unsigned long n, after; unsigned char *data = nullptr; bool on = false;
	if (XGetWindowProperty(dpy, root, A[PHOENIX_HOLD], 0, 1, False, XA_CARDINAL, &type, &fmt, &n, &after, &data) == Success && data) {
		on = n && *(long *)data != 0;
		XFree(data);
	}
	return on;
}

static void set_client_list() {
	XChangeProperty(dpy, root, A[NET_CLIENTS], XA_WINDOW, 32, PropModeReplace, (unsigned char *)apps.data(), (int)apps.size());
}

static void focus_top() {
	if (apps.empty()) { XSetInputFocus(dpy, PointerRoot, RevertToPointerRoot, CurrentTime); XDeleteProperty(dpy, root, A[NET_ACTIVE]); return; }
	Window w = apps.back();
	XSetInputFocus(dpy, w, RevertToPointerRoot, CurrentTime);
	XChangeProperty(dpy, root, A[NET_ACTIVE], XA_WINDOW, 32, PropModeReplace, (unsigned char *)&w, 1);
}

// die Stapelordnung herstellen (siehe oben)
static void restack() {
	if (hold) {
		for (auto it = apps.rbegin(); it != apps.rend(); ++it) XLowerWindow(dpy, *it);   // (die neueste zuerst: die älteste liegt zuunterst)
	} else {
		for (Window w : apps) XRaiseWindow(dpy, w);   // (die neueste zuletzt: oben)
		Window r, p, *kids = nullptr; unsigned int n = 0;   // override-redirect-Fenster (Vorhang, Toasts) wieder darüber
		if (XQueryTree(dpy, root, &r, &p, &kids, &n)) {
			for (unsigned int i = 0; i < n; i++) {
				XWindowAttributes wa;
				if (kids[i] != check && XGetWindowAttributes(dpy, kids[i], &wa) && wa.override_redirect && wa.map_state == IsViewable)
					XRaiseWindow(dpy, kids[i]);
			}
			if (kids) XFree(kids);
		}
	}
}

static void fullscreen(Window w) {
	XMoveResizeWindow(dpy, w, 0, 0, (unsigned)sw, (unsigned)sh);
	XSetWindowBorderWidth(dpy, w, 0);
	XChangeProperty(dpy, w, A[NET_STATE], XA_ATOM, 32, PropModeReplace, (unsigned char *)&A[NET_FULLSCREEN], 1);
}

static void manage(Window w) {
	if (managed(w)) return;
	XWindowAttributes wa;
	if (!XGetWindowAttributes(dpy, w, &wa) || wa.override_redirect) return;
	XClassHint ch = { nullptr, nullptr };
	XGetClassHint(dpy, w, &ch);
	log("Fenster 0x%lx (%s)%s", w, ch.res_class ? ch.res_class : "?", hold ? " unter dem Vorhang" : "");
	if (ch.res_name) XFree(ch.res_name);
	if (ch.res_class) XFree(ch.res_class);
	XSelectInput(dpy, w, PropertyChangeMask | StructureNotifyMask);
	fullscreen(w);
	long state[2] = { 1 /* NormalState */, 0 };
	XChangeProperty(dpy, w, A[WM_STATE], A[WM_STATE], 32, PropModeReplace, (unsigned char *)state, 2);
	apps.push_back(w);
	set_client_list();
}

static void unmanage(Window w) {
	auto it = std::find(apps.begin(), apps.end(), w);
	if (it == apps.end()) return;
	apps.erase(it);
	log("Fenster 0x%lx weg", w);
	set_client_list();
	focus_top();
}

static void configure_request(const XConfigureRequestEvent &e) {
	// Lage und Größe stehen fest (Vollbild), Stapeln bestimmt nur der Fenstermanager: nur die Größe anwenden und dem
	// Programm die tatsächliche Lage melden (ICCCM 4.1.5)
	XWindowChanges wc = {}; wc.x = 0; wc.y = 0; wc.width = sw; wc.height = sh; wc.border_width = 0;
	XConfigureWindow(dpy, e.window, CWX | CWY | CWWidth | CWHeight | CWBorderWidth, &wc);
	XConfigureEvent ce = {};
	ce.type = ConfigureNotify; ce.display = dpy; ce.event = e.window; ce.window = e.window;
	ce.x = 0; ce.y = 0; ce.width = sw; ce.height = sh; ce.border_width = 0; ce.above = None; ce.override_redirect = False;
	XSendEvent(dpy, e.window, False, StructureNotifyMask, (XEvent *)&ce);
}

static int set_hold(const char *v) {
	dpy = XOpenDisplay(nullptr);
	if (!dpy) { fprintf(stderr, "phoenix-wm: kein X-Display\n"); return 3; }
	long on = strcmp(v, "0") != 0;
	XChangeProperty(dpy, DefaultRootWindow(dpy), XInternAtom(dpy, "_PHOENIX_HOLD", False), XA_CARDINAL, 32, PropModeReplace, (unsigned char *)&on, 1);
	XSync(dpy, False);
	XCloseDisplay(dpy);
	return 0;
}

int main(int argc, char **argv) {
	if (argc == 3 && !strcmp(argv[1], "--hold")) return set_hold(argv[2]);
	if (argc != 1) { fprintf(stderr, "Nutzung: phoenix-wm | phoenix-wm --hold 1|0\n"); return 2; }
	setvbuf(stderr, nullptr, _IOLBF, 0);
	dpy = XOpenDisplay(nullptr);
	if (!dpy) { fprintf(stderr, "phoenix-wm: kein X-Display\n"); return 3; }
	root = DefaultRootWindow(dpy);
	XInternAtoms(dpy, (char **)ATOM_NAMES, NATOMS, False, A);
	XWindowAttributes ra; XGetWindowAttributes(dpy, root, &ra); sw = ra.width; sh = ra.height;

	XSetErrorHandler(another_wm);
	XSelectInput(dpy, root, SubstructureRedirectMask | SubstructureNotifyMask | StructureNotifyMask | PropertyChangeMask);
	XSync(dpy, False);
	XSetErrorHandler(ignore_errors);

	// EWMH: wer der Fenstermanager ist und was er kann
	check = XCreateSimpleWindow(dpy, root, -1, -1, 1, 1, 0, 0, 0);
	XChangeProperty(dpy, root, A[NET_CHECK], XA_WINDOW, 32, PropModeReplace, (unsigned char *)&check, 1);
	XChangeProperty(dpy, check, A[NET_CHECK], XA_WINDOW, 32, PropModeReplace, (unsigned char *)&check, 1);
	XChangeProperty(dpy, check, A[NET_WM_NAME], A[UTF8], 8, PropModeReplace, (const unsigned char *)"Phoenix", 7);
	Atom supported[] = { A[NET_SUPPORTED], A[NET_CHECK], A[NET_WM_NAME], A[NET_STATE], A[NET_FULLSCREEN], A[NET_ACTIVE], A[NET_CLIENTS] };
	XChangeProperty(dpy, root, A[NET_SUPPORTED], XA_ATOM, 32, PropModeReplace, (unsigned char *)supported, sizeof supported / sizeof *supported);
	hold = read_hold();

	// was schon da ist (Neustart des Fenstermanagers in einer laufenden Sitzung)
	Window r, p, *kids = nullptr; unsigned int n = 0;
	if (XQueryTree(dpy, root, &r, &p, &kids, &n)) {
		for (unsigned int i = 0; i < n; i++) {
			XWindowAttributes wa;
			if (XGetWindowAttributes(dpy, kids[i], &wa) && !wa.override_redirect && wa.map_state == IsViewable) manage(kids[i]);
		}
		if (kids) XFree(kids);
	}
	restack(); focus_top();
	log("läuft (%dx%d, Halten %s)", sw, sh, hold ? "an" : "aus");

	for (;;) {
		XEvent e;
		XNextEvent(dpy, &e);
		switch (e.type) {
		case MapRequest:   // erst einordnen (auch ein ungemapptes Fenster lässt sich stapeln), dann zeigen: es erscheint gleich an seinem Platz
			manage(e.xmaprequest.window);
			if (managed(e.xmaprequest.window)) restack();
			XMapWindow(dpy, e.xmaprequest.window);
			if (managed(e.xmaprequest.window)) focus_top();
			break;
		case ConfigureRequest:
			configure_request(e.xconfigurerequest);
			break;
		case UnmapNotify:
			if (e.xunmap.event == root && !e.xunmap.send_event) break;   // (die Kopie an Root; das Fenster selbst meldet es auch)
			if (managed(e.xunmap.window)) {
				long state[2] = { 0 /* WithdrawnState */, 0 };
				XChangeProperty(dpy, e.xunmap.window, A[WM_STATE], A[WM_STATE], 32, PropModeReplace, (unsigned char *)state, 2);
				unmanage(e.xunmap.window);
			}
			break;
		case DestroyNotify:
			unmanage(e.xdestroywindow.window);
			break;
		case ConfigureNotify:
			if (e.xconfigure.window == root && (e.xconfigure.width != sw || e.xconfigure.height != sh)) {   // (xrandr: neue Bildschirmgröße)
				sw = e.xconfigure.width; sh = e.xconfigure.height;
				log("Bildschirm %dx%d", sw, sh);
				for (Window w : apps) fullscreen(w);
			}
			break;
		case PropertyNotify:
			if (e.xproperty.window == root && e.xproperty.atom == A[PHOENIX_HOLD]) {
				const bool h = read_hold();
				if (h != hold) { hold = h; log("Halten %s", hold ? "an" : "aus"); restack(); }
			}
			break;
		case ClientMessage: {
			const XClientMessageEvent &c = e.xclient;
			if (c.message_type == A[NET_STATE] && managed(c.window))   // Vollbild an/aus: hier ist alles Vollbild
				XChangeProperty(dpy, c.window, A[NET_STATE], XA_ATOM, 32, PropModeReplace, (unsigned char *)&A[NET_FULLSCREEN], 1);
			else if (c.message_type == A[NET_ACTIVE] && managed(c.window))
				XSetInputFocus(dpy, c.window, RevertToPointerRoot, CurrentTime);
			break;
		}
		default: break;
		}
	}
}
