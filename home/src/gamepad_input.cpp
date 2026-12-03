#include "input_probe.h"
#include "gamepad_input.h"
#include <QDir>
#include <QGuiApplication>
#include <QKeyEvent>
#include <QSocketNotifier>
#include <QWindow>
#include <cerrno>
#include <fcntl.h>
#include <linux/input.h>
#include <unistd.h>

static bool test_bit(const unsigned long *bits, int n) { return (bits[n / (8 * sizeof(long))] >> (n % (8 * sizeof(long)))) & 1; }

GamepadInput::GamepadInput(QObject *parent) : QObject(parent) {
	connect(&rescan, &QTimer::timeout, this, &GamepadInput::scan);
	if (!qgetenv("PHOENIX_PROBE").contains("nopadscan")) rescan.start(2000);
	repeat.setSingleShot(false);
	connect(&repeat, &QTimer::timeout, this, [this] {
		if (!repeatKey) { repeat.stop(); return; }
		key(repeatKey, true); key(repeatKey, false);
		repeat.setInterval(120);   // (nach der ersten, längeren Pause schneller)
	});
	scan();
}

GamepadInput::~GamepadInput() {
	for (const Dev &d : devs) ::close(d.fd);
}

void GamepadInput::scan() {
	const QStringList names = QDir("/dev/input").entryList({"event*"}, QDir::System);
	for (const QString &name : names) {
		const QString path = "/dev/input/" + name;
		if (devs.contains(path)) continue;
		if (!inputIsGamepad(name)) continue;   // (Touchscreen, Tasten, Sensoren: gar nicht erst öffnen)
		const int fd = ::open(path.toLocal8Bit().constData(), O_RDONLY | O_NONBLOCK | O_CLOEXEC);
		if (fd < 0) continue;
		unsigned long keys[(KEY_MAX + 1) / (8 * sizeof(long)) + 1] = {};
		ioctl(fd, EVIOCGBIT(EV_KEY, sizeof keys), keys);
		if (!test_bit(keys, BTN_SOUTH)) { ::close(fd); continue; }   // kein Gamepad (Touchscreen, Tasten, Sensoren)
		auto *n = new QSocketNotifier(fd, QSocketNotifier::Read, this);
		connect(n, &QSocketNotifier::activated, this, [this, path] { read_dev(path); });
		devs.insert(path, {fd, n});
		char nm[128] = {}; ioctl(fd, EVIOCGNAME(sizeof nm - 1), nm);
		qInfo("Gamepad: %s (%s)", nm, qPrintable(path));
	}
}

void GamepadInput::read_dev(const QString &path) {
	const Dev d = devs.value(path);
	input_event ev[32];
	for (;;) {
		const ssize_t r = ::read(d.fd, ev, sizeof ev);
		if (r < 0 && errno == EAGAIN) return;
		if (r <= 0) {   // Gerät weg (Handy getrennt, Controller aus): schließen, beim nächsten scan() wieder da
			d.n->setEnabled(false); d.n->deleteLater(); ::close(d.fd); devs.remove(path);
			return;
		}
		for (int i = 0; i < int(r / sizeof(input_event)); i++) {
			const input_event &e = ev[i];
			if (e.type == EV_KEY && e.value != 2) {
				const bool down = e.value == 1;
				switch (e.code) {
				case BTN_SOUTH: case BTN_START: key(Qt::Key_Return, down); break;   // ✕ / Start: spielen
				case BTN_EAST: key(Qt::Key_Escape, down); break;                   // ○: zurück
				case BTN_NORTH: key(Qt::Key_Menu, down); break;                    // △: Optionen
				case BTN_WEST: key(Qt::Key_Space, down); break;                    // □: Zweitfunktion
				case BTN_TL: key(Qt::Key_PageUp, down); break;                     // L1: Reiter links
				case BTN_TR: key(Qt::Key_PageDown, down); break;                   // R1: Reiter rechts
				case BTN_MODE: case BTN_SELECT: key(Qt::Key_Home, down); break;    // Guide/Select: Schnellmenü
				case BTN_DPAD_LEFT: hat[0] = down ? -1 : 0; dir(0, hat[0]); break;
				case BTN_DPAD_RIGHT: hat[0] = down ? 1 : 0; dir(0, hat[0]); break;
				case BTN_DPAD_UP: hat[1] = down ? -1 : 0; dir(1, hat[1]); break;
				case BTN_DPAD_DOWN: hat[1] = down ? 1 : 0; dir(1, hat[1]); break;
				}
			} else if (e.type == EV_ABS) {
				if (e.code == ABS_HAT0X) { hat[0] = e.value < 0 ? -1 : e.value > 0; dir(0, hat[0] ? hat[0] : stick[0]); }
				else if (e.code == ABS_HAT0Y) { hat[1] = e.value < 0 ? -1 : e.value > 0; dir(1, hat[1] ? hat[1] : stick[1]); }
				else if (e.code == ABS_Z || e.code == ABS_RZ) {   // LT/RT (das Handy-Pad schickt L/R so): wie L1/R1
					const int t = e.code == ABS_RZ;
					input_absinfo ai {}; ioctl(d.fd, EVIOCGABS(e.code), &ai);
					const bool on = e.value > ai.minimum + (ai.maximum - ai.minimum) / 2;
					if (on != trig[t]) { trig[t] = on; key(t ? Qt::Key_PageDown : Qt::Key_PageUp, on); }
				}
				else if (e.code == ABS_X || e.code == ABS_Y) {   // linker Stick: über die halbe Auslenkung zählt als Richtung
					const int a = e.code == ABS_Y;
					input_absinfo ai {}; ioctl(d.fd, EVIOCGABS(e.code), &ai);
					const int mid = (ai.minimum + ai.maximum) / 2, half = (ai.maximum - ai.minimum) / 4;
					stick[a] = e.value < mid - half ? -1 : e.value > mid + half ? 1 : 0;
					if (!hat[a]) dir(a, stick[a]);
				}
			}
		}
	}
}

void GamepadInput::dir(int axis, int v) {
	if (v == held[axis]) return;
	held[axis] = v;
	const int k = axis == 0 ? (v < 0 ? Qt::Key_Left : Qt::Key_Right) : (v < 0 ? Qt::Key_Up : Qt::Key_Down);
	if (v) { key(k, true); key(k, false); repeatKey = k; repeat.start(400); }
	else if (!held[0] && !held[1]) { repeatKey = 0; repeat.stop(); }
}

void GamepadInput::key(int qtKey, bool down) {
	QWindow *w = QGuiApplication::focusWindow();
	if (!w && !QGuiApplication::topLevelWindows().isEmpty()) w = QGuiApplication::topLevelWindows().first();
	if (!w) return;
	auto *ev = new QKeyEvent(down ? QEvent::KeyPress : QEvent::KeyRelease, qtKey, Qt::NoModifier);
	QCoreApplication::postEvent(w, ev);
}
