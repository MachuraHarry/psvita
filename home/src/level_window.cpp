#include "level_window.h"
#include <QBitmap>
#include <QFile>
#include <QGuiApplication>
#include <QPainter>
#include <QPainterPath>
#include <QScreen>
#include <cmath>

static const int W = 460, H = 76, RADIUS = 38, TOP = 36;   // in Spielerkoordinaten (Querformat, Raster 1920x1200)

LevelWindow::LevelWindow(QWidget *parent) : QWidget(parent) {
	setWindowFlags(Qt::Tool | Qt::FramelessWindowHint | Qt::WindowStaysOnTopHint | Qt::X11BypassWindowManagerHint |
	               Qt::WindowDoesNotAcceptFocus);
	setAttribute(Qt::WA_ShowWithoutActivating);
	setAttribute(Qt::WA_TransparentForMouseEvents);
	setAttribute(Qt::WA_OpaquePaintEvent);
	m_hide.setSingleShot(true);
	connect(&m_hide, &QTimer::timeout, this, &QWidget::hide);
}

// ein Lautsprecher (mit Wellen je nach Pegel, durchgestrichen bei stumm) oder eine Sonne, weiß
static void glyph(QPainter &p, const QString &kind, int percent, QRectF r) {
	p.setPen(Qt::NoPen); p.setBrush(Qt::white);
	const double cx = r.center().x(), cy = r.center().y(), s = r.height();
	if (kind == "brightness") {
		p.drawEllipse(QPointF(cx, cy), s * 0.2, s * 0.2);
		QPen pen(Qt::white, s * 0.07, Qt::SolidLine, Qt::RoundCap); p.setPen(pen);
		for (int i = 0; i < 8; i++) {
			const double a = i * M_PI / 4;
			p.drawLine(QPointF(cx + std::cos(a) * s * 0.3, cy + std::sin(a) * s * 0.3), QPointF(cx + std::cos(a) * s * 0.42, cy + std::sin(a) * s * 0.42));
		}
		return;
	}
	QPainterPath body;   // Lautsprecher: Kasten und Trichter
	const double x0 = r.left() + s * 0.08;
	body.moveTo(x0, cy - s * 0.12); body.lineTo(x0 + s * 0.16, cy - s * 0.12); body.lineTo(x0 + s * 0.36, cy - s * 0.32);
	body.lineTo(x0 + s * 0.36, cy + s * 0.32); body.lineTo(x0 + s * 0.16, cy + s * 0.12); body.lineTo(x0, cy + s * 0.12); body.closeSubpath();
	p.drawPath(body);
	QPen pen(Qt::white, s * 0.07, Qt::SolidLine, Qt::RoundCap); p.setPen(pen); p.setBrush(Qt::NoBrush);
	if (kind == "mute" || percent == 0) {
		p.drawLine(QPointF(x0 + s * 0.5, cy - s * 0.14), QPointF(x0 + s * 0.78, cy + s * 0.14));
		p.drawLine(QPointF(x0 + s * 0.78, cy - s * 0.14), QPointF(x0 + s * 0.5, cy + s * 0.14));
		return;
	}
	const int waves = percent > 66 ? 3 : percent > 33 ? 2 : 1;
	for (int i = 0; i < waves; i++) {
		const double rr = s * (0.2 + 0.14 * i);
		p.drawArc(QRectF(x0 + s * 0.36 - rr, cy - rr, 2 * rr, 2 * rr), -45 * 16, 90 * 16);
	}
}

QImage LevelWindow::render(const QString &kind, int percent) const {
	QImage img(W, H, QImage::Format_ARGB32_Premultiplied);
	img.fill(Qt::transparent);
	QPainter p(&img);
	p.setRenderHint(QPainter::Antialiasing);
	p.setPen(QPen(QColor(255, 255, 255, 26), 1));
	p.setBrush(QColor("#1c1e24"));   // (Theme.menuSolid)
	p.drawRoundedRect(QRectF(0.5, 0.5, W - 1, H - 1), RADIUS, RADIUS);
	glyph(p, kind, percent, QRectF(22, 14, 48, 48));
	const double bx = 92, bw = 270, by = H / 2.0;
	p.setPen(Qt::NoPen);
	p.setBrush(QColor(255, 255, 255, 46));
	p.drawRoundedRect(QRectF(bx, by - 4, bw, 8), 4, 4);
	p.setBrush(kind == "mute" ? QColor(255, 255, 255, 110) : QColor(Qt::white));
	p.drawRoundedRect(QRectF(bx, by - 4, bw * qBound(0, percent, 100) / 100.0, 8), 4, 4);
	QFont f("Noto Sans"); f.setPixelSize(26); f.setWeight(QFont::Medium);
	p.setFont(f); p.setPen(Qt::white);
	p.drawText(QRectF(bx + bw + 14, 0, W - (bx + bw + 14) - 22, H), Qt::AlignVCenter | Qt::AlignRight,
	           kind == "mute" ? QStringLiteral("Stumm") : QString::number(qBound(0, percent, 100)));
	return img;
}

void LevelWindow::showLevel(const QString &kind, int percent) {
	const QRect sg = QGuiApplication::primaryScreen() ? QGuiApplication::primaryScreen()->geometry() : QRect(0, 0, 1920, 1200);
	int rot = 0;
	if (sg.width() < sg.height()) {   // X hochkant: wie Toasts und Vorhang drehen
		QByteArray r;
		for (const char *path : { "/tmp/phoenix-game-rotate", "/tmp/phoenix-orientation" }) {
			QFile f(path);
			if (f.open(QIODevice::ReadOnly)) { r = f.readAll().trimmed(); if (r == "left" || r == "right") break; }
		}
		rot = r == "left" ? -90 : 90;
	}
	const int lw = rot ? sg.height() : sg.width();   // Spielerseite
	const double k = (rot ? sg.width() : sg.height()) / 1200.0;
	QImage img = render(kind, percent);
	if (k != 1.0) img = img.scaled(qRound(W * k), qRound(H * k), Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
	const int cw = img.width(), ch = img.height(), x0 = (lw - cw) / 2, y0 = qRound(TOP * k);
	QRect at;
	if (rot == 90) { img = img.transformed(QTransform().rotate(90)); at = QRect(sg.width() - (y0 + ch), x0, ch, cw); }
	else if (rot == -90) { img = img.transformed(QTransform().rotate(-90)); at = QRect(y0, sg.height() - (x0 + cw), ch, cw); }
	else at = QRect(x0, y0, cw, ch);
	m_img = img;
	setGeometry(at.translated(sg.topLeft()));
	setMask(QBitmap::fromImage(img.createAlphaMask(Qt::ThresholdDither)));   // (runde Enden ohne Compositor: XShape)
	show();
	raise();
	update();
	m_hide.start(1600);
}

void LevelWindow::paintEvent(QPaintEvent *) {
	QPainter p(this);
	p.drawImage(0, 0, m_img);
}
