#include "frame_pacer.h"
#include <QEvent>
#include <QQuickWindow>
#include <EGL/egl.h>

FramePacer::FramePacer(QObject *parent) : QObject(parent) {
	m_calm.setSingleShot(true);
	m_calm.setInterval(4000);
	connect(&m_calm, &QTimer::timeout, this, &FramePacer::update);
}

void FramePacer::attach(QQuickWindow *win) {
	m_win = win;
	win->installEventFilter(this);
	// im Render-Thread, der Kontext ist aktuell: das Swap-Intervall gilt für die Oberfläche dieses Fensters
	connect(win, &QQuickWindow::beforeRendering, this, [this] {
		const int want = m_want.load(std::memory_order_relaxed);
		if (want == m_applied) return;
		const EGLDisplay d = eglGetCurrentDisplay();
		if (d != EGL_NO_DISPLAY && eglSwapInterval(d, want)) m_applied = want;
	}, Qt::DirectConnection);
	poke();
}

void FramePacer::setIdleFps(int fps) {
	if (fps != 60 && fps != 30 && fps != 20 && fps != 15) fps = 20;
	if (fps == m_idleFps) return;
	m_idleFps = fps;
	update();
	emit changed();
}

void FramePacer::setHold(bool h) {
	if (h == m_hold) return;
	m_hold = h;
	if (!h) m_calm.start();   // (nach dem Ende noch ein paar Sekunden flüssig)
	update();
	emit changed();
}

void FramePacer::poke() {
	m_calm.start();
	update();
}

bool FramePacer::eventFilter(QObject *, QEvent *e) {
	switch (e->type()) {
	case QEvent::KeyPress: case QEvent::KeyRelease: case QEvent::MouseButtonPress: case QEvent::MouseMove:
	case QEvent::TouchBegin: case QEvent::TouchUpdate: case QEvent::TouchEnd: case QEvent::Wheel:
		poke();
		break;
	default: break;
	}
	return false;
}

void FramePacer::update() {
	const bool idle = !m_hold && !m_calm.isActive();
	const int want = idle ? qMax(1, 60 / m_idleFps) : 1;
	const int was = m_want.exchange(want, std::memory_order_relaxed);
	if (was != want && m_win) m_win->update();   // (ein Bild anstoßen, damit das neue Intervall auch ohne Animation greift)
	if (idle != m_idle) { m_idle = idle; emit changed(); }
}
