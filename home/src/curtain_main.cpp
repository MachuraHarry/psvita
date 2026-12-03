// phoenix-curtain: der Schleier über den Übergängen Dashboard <-> Spiel (wie bei der PS5 ohne sichtbaren Fensterwechsel).
// Das Dashboard öffnet ihn am Ende seiner Startanimation mit demselben Bild (Spiel-Icon und Titel in der Mitte, warmer
// Schein dahinter, oranger Ladebalken, Phoenix-Logo unten rechts) und schließt sich erst, wenn der Schleier steht
// (--ready-file). Dahinter dreht die Sitzung den Bildschirm, das Spielfenster entsteht; der Schleier geht, sobald die
// Stop-Datei auftaucht (home/session.sh legt sie an, wenn das Spiel seine ersten Bilder ausgibt; das Dashboard nach
// seinem ersten Bild).
//
//   phoenix-curtain [--boot] [--image <png>] [--game-icon <png>] [--game-title <text>] [--phase-ms <epoch-ms>]
//                 [--ready-file <pfad>] [--stop-file <pfad>] [--timeout <s>]
// (nicht --icon/--title: die nimmt QApplication selbst als -icon/-title für sich und entfernt sie)
// --boot zeigt --image im Vollbild, ohne Animation: dasselbe Standbild wie auf dem Framebuffer. Das Dashboard blendet
//        es aus, sobald sein erstes Bild draußen ist.
// ohne --game-icon/--game-title (Rückweg vom Spiel, session.sh): Logo in der Mitte, Ladebalken darunter.
// --phase-ms: Startzeit des Ladebalkens (ms seit 1970, Date.now() im Dashboard) -- das Lauflicht läuft nahtlos weiter.
//
// Gestaltung und Lage wie das Ende der Startanimation in Main.qml (launchAnim): beide müssen pixelgleich bleiben.
// Zeichnen: Grund, Schein, Icon und Titel einmal in ein Bild (statisch); im Takt (16 ms, zeitbasiert) werden nur die
// Rechtecke von Ladebalken und Logo neu gezeichnet -- die Software-Zeichnung bleibt so auch auf den A53 billig.
//
// Drehung: wie die Toasts (toast_window.cpp) -- steht X hochkant, wird das Bild gedreht gezeichnet (Lage aus
// /tmp/phoenix-game-rotate, sonst /tmp/phoenix-orientation). Ändert sich die Lage oder die Bildschirmgröße (xrandr
// dahinter), passt sich das Fenster sofort an.
#include <QApplication>
#include <QDateTime>
#include <QElapsedTimer>
#include <QFile>
#include <QFont>
#include <QImage>
#include <QLinearGradient>
#include <QPaintEvent>
#include <QPainter>
#include <QProcess>
#include <QRadialGradient>
#include <QScreen>
#include <QTimer>
#include <QWidget>
#include <csignal>
#include <cmath>

static const QColor BG("#070201");
static const QColor FIRE_RED("#DE2601"), FIRE_ORANGE("#F55704"), FIRE_YELLOW("#FFC857");
// Ladebalken (Main.qml: launchBar): Spur 360x6, Lauflicht 40 % breit, hin und her in 2 x 1400 ms
static const double BAR_W = 360, BAR_H = 6, BAR_SEG = 0.4, BAR_PERIOD = 2800;
static const double PULSE_PERIOD = 2400;   // Glühen des Logos: Deckkraft 0,55 .. 0,9
static const double LEAVE_MS = 350;

// Lage des Lauflichts (0..1) zur Zeit t: hin und zurück, jeweils sanft an- und auslaufend (wie Main.qml barPos)
static double barPos(double t) {
	const double u = std::fmod(std::max(0.0, t), BAR_PERIOD) / BAR_PERIOD;
	const double x = u < 0.5 ? u * 2 : 2 - u * 2;
	return x < 0.5 ? 4 * x * x * x : 1 - std::pow(-2 * x + 2, 3) / 2;   // InOutCubic
}
static double pulse(double t) { return 0.725 + 0.175 * std::sin(2 * M_PI * t / PULSE_PERIOD); }
// Schein: Orange in der Mitte, nach außen Rot, Deckkraft 0,20 * (1 - r)^2 -- ohne sichtbare Kante (Main.qml launchGlow)
static const int GLOW_STOPS = 8;
static QColor glowColor(double r) {
	const double a = 0.20 * (1 - r) * (1 - r);
	QColor c = QColor::fromRgbF(float(0.961 - 0.090 * r), float(0.341 - 0.192 * r), float(0.016 - 0.012 * r));   // F55704 -> DE2601
	c.setAlphaF(float(a));
	return c;
}

class Curtain : public QWidget {
public:
	QImage icon, splash, logoSrc;
	QString title, readyFile, stopFile;
	bool boot = false;
	bool readyWritten = false;
	qint64 phaseOrigin = 0;   // ms seit 1970: Null der Balken- und Glühanimation
	double fade = 1.0;        // Deckkraft des Inhalts: geht beim Wegnehmen auf 0 (auf den Grund #070201)
	int rot = 0;              // 0, -90 (left), 90 (right)
	QImage layer;             // statischer Teil, in Fensterkoordinaten (schon gedreht)
	QImage logo;              // Logo in Zielgröße
	QTransform xf;            // Spielerkoordinaten (quer, 1920x1200-Raster) -> Fenster
	double k = 1, lw = 1920, lh = 1200;
	QRectF barRect, logoRect;  // in Spielerkoordinaten

	Curtain() {
		setWindowFlags(Qt::Tool | Qt::FramelessWindowHint | Qt::WindowStaysOnTopHint | Qt::X11BypassWindowManagerHint |
		               Qt::WindowDoesNotAcceptFocus);
		setAttribute(Qt::WA_ShowWithoutActivating);
		setAttribute(Qt::WA_OpaquePaintEvent);
		setAttribute(Qt::WA_NoSystemBackground);
		setCursor(Qt::BlankCursor);
	}
	bool plain() const { return icon.isNull() && title.isEmpty(); }
	double now() const { return double(QDateTime::currentMSecsSinceEpoch() - phaseOrigin); }

	int readRotation() const {
		if (width() >= height()) return 0;
		// X steht hochkant: wie das Spiel dreht (phoenix-game-rotate), sonst die Lage des Tablets (auto-rotate.sh --self),
		// sonst "right" -- wie das Bootbild beim Bootloader, 90° im Uhrzeigersinn
		QByteArray r;
		for (const char *path : { "/tmp/phoenix-game-rotate", "/tmp/phoenix-orientation" }) {
			QFile f(path);
			if (f.open(QIODevice::ReadOnly)) { r = f.readAll().trimmed(); if (r == "left" || r == "right") break; }
		}
		return r == "left" ? -90 : 90;
	}
	void fit() {
		QScreen *s = QGuiApplication::primaryScreen();
		setGeometry(s ? s->geometry() : QRect(0, 0, 1920, 1200));
		relayout();
	}
	void relayout() {
		rot = readRotation();
		lw = rot ? height() : width();
		lh = rot ? width() : height();
		k = lh / 1200.0;
		xf = QTransform();
		if (rot == -90) { xf.translate(0, height()); xf.rotate(-90); }
		else if (rot == 90) { xf.translate(width(), 0); xf.rotate(90); }
		// Lage von Ladebalken und Logo (Main.qml launchBar/launchLogo)
		const double aspect = logoSrc.isNull() ? 0.65 : double(logoSrc.width()) / logoSrc.height();
		if (plain()) {
			const double h = 180 * k;
			logoRect = QRectF((lw - h * aspect) / 2, lh / 2 - 60 * k - h / 2, h * aspect, h);
			barRect = QRectF((lw - BAR_W * k) / 2, lh / 2 + 110 * k, BAR_W * k, BAR_H * k);
		} else {
			const double h = 64 * k;
			logoRect = QRectF(lw - 92 * k - h * aspect, lh - 70 * k - h, h * aspect, h);
			barRect = QRectF((lw - BAR_W * k) / 2, lh / 2 + 260 * k, BAR_W * k, BAR_H * k);
		}
		logo = logoSrc.isNull() ? QImage() : logoSrc.scaled(logoRect.size().toSize(), Qt::KeepAspectRatio, Qt::SmoothTransformation);
		buildLayer();
		update();
	}
	// Grund, Schein, Icon, Titel (bzw. das Bootbild) -- alles, was sich nicht bewegt
	void buildLayer() {
		layer = QImage(size(), QImage::Format_RGB32);
		layer.fill(BG);
		QPainter p(&layer);
		p.setRenderHint(QPainter::Antialiasing);
		p.setRenderHint(QPainter::SmoothPixmapTransform);
		p.setTransform(xf);
		if (boot) {   // Vollbild, dieselben Pixel wie die PNG auf dem Framebuffer
			if (!splash.isNull()) p.drawImage(QRectF(0, 0, lw, lh), splash);
			return;
		}
		// warmer Schein hinter Icon bzw. Logo (Main.qml launchGlow)
		const QPointF c(lw / 2, lh / 2 - 60 * k);
		const double R = 560 * k;
		QRadialGradient g(c, R);
		for (int i = 0; i <= GLOW_STOPS; i++) g.setColorAt(double(i) / GLOW_STOPS, glowColor(double(i) / GLOW_STOPS));
		p.fillRect(QRectF(c.x() - R, c.y() - R, 2 * R, 2 * R), g);
		if (!icon.isNull())   // dieselbe Lage wie das Ende der Startanimation im Dashboard (Main.qml launchAnim)
			p.drawImage(QRectF((lw - 300 * k) / 2, (lh - 300 * k) / 2 - 60 * k, 300 * k, 300 * k), icon);
		if (!title.isEmpty()) {
			QFont f("Noto Sans"); f.setPixelSize(int(44 * k)); f.setWeight(QFont::Light);
			p.setFont(f); p.setPen(QColor("#ffffff"));
			p.drawText(QRectF(0, lh / 2 + 150 * k, lw, 70 * k), Qt::AlignHCenter | Qt::AlignTop, title);
		}
	}
	// Ladebalken und Logo zur Zeit t (Spielerkoordinaten, Painter schon transformiert)
	void drawMoving(QPainter &p, double t) {
		const double r = BAR_H * k / 2;
		p.setPen(Qt::NoPen);
		p.setBrush(QColor(255, 255, 255, 26));
		p.drawRoundedRect(barRect, r, r);
		const double sw = barRect.width() * BAR_SEG;
		const QRectF seg(barRect.x() + barPos(t) * (barRect.width() - sw), barRect.y(), sw, barRect.height());
		QLinearGradient lg(seg.topLeft(), seg.topRight());
		lg.setColorAt(0, FIRE_RED); lg.setColorAt(0.55, FIRE_ORANGE); lg.setColorAt(1, FIRE_YELLOW);
		p.setBrush(lg);
		p.drawRoundedRect(seg, r, r);
		if (!logo.isNull()) {
			const double o = p.opacity();
			p.setOpacity(o * pulse(t));
			p.drawImage(logoRect, logo);
			p.setOpacity(o);
		}
	}
	QRect dirtyRect() const {   // Fensterrechteck von Balken und Logo (mit Rand für die Kantenglättung)
		return xf.mapRect(barRect.adjusted(-2, -2, 2, 2)).toAlignedRect() | xf.mapRect(logoRect.adjusted(-2, -2, 2, 2)).toAlignedRect();
	}
protected:
	void paintEvent(QPaintEvent *e) override {
		QPainter p(this);
		const QRect r = e->rect();
		if (fade >= 1) p.drawImage(r, layer, r);
		else {
			p.fillRect(r, BG);
			p.setOpacity(fade);
			p.drawImage(r, layer, r);
		}
		if (!boot) {
			p.setRenderHint(QPainter::Antialiasing);
			p.setRenderHint(QPainter::SmoothPixmapTransform);
			p.setTransform(xf);
			drawMoving(p, now());
		}
		if (!readyWritten && !readyFile.isEmpty()) {   // das erste Bild ist gezeichnet: der Schleier steht
			QTimer::singleShot(30, [this] { QFile f(readyFile); if (f.open(QIODevice::WriteOnly)) f.write("1"); });
			readyWritten = true;
		}
	}
};

int main(int argc, char *argv[]) {
	QApplication app(argc, argv);
	app.setApplicationName("phoenix-curtain");
	Curtain c;
	int timeout = -1;
	const QStringList a = app.arguments();
	for (int i = 1; i < a.size(); i++) {
		const QString &s = a[i];
		auto next = [&]() { return i + 1 < a.size() ? a[++i] : QString(); };
		if (s == "--boot") c.boot = true;
		else if (s == "--image") c.splash.load(next());
		else if (s == "--game-icon") c.icon.load(next());
		else if (s == "--game-title") c.title = next();
		else if (s == "--phase-ms") c.phaseOrigin = next().toLongLong();
		else if (s == "--ready-file") c.readyFile = next();
		else if (s == "--stop-file") c.stopFile = next();
		else if (s == "--timeout") timeout = next().toInt();
	}
	if (timeout < 0) timeout = c.boot ? 120 : 25;
	if (c.phaseOrigin <= 0) c.phaseOrigin = QDateTime::currentMSecsSinceEpoch();
	if (!c.readyFile.isEmpty()) QFile::remove(c.readyFile);
	if (!c.stopFile.isEmpty()) QFile::remove(c.stopFile);
	if (!c.icon.isNull()) c.icon = c.icon.scaled(600, 600, Qt::KeepAspectRatio, Qt::SmoothTransformation);
	if (!c.boot) c.logoSrc.load(QStringLiteral(":/phoenix-logo-512.png"));
	std::signal(SIGTERM, [](int) { QCoreApplication::quit(); });
	// beim Gehen "Halten" des Fenstermanagers wegnehmen (phoenix-wm --hold 0): dahinter entstandene Fenster dürfen nach oben
	const QString wm = QCoreApplication::applicationDirPath() + "/phoenix-wm";
	QObject::connect(&app, &QCoreApplication::aboutToQuit, [wm] { if (QFile::exists(wm)) QProcess::execute(wm, {"--hold", "0"}); });
	c.fit();
	c.show();
	c.raise();
	if (QScreen *s = QGuiApplication::primaryScreen())
		QObject::connect(s, &QScreen::geometryChanged, &c, [&c] { c.fit(); c.raise(); });
	// Takt: 16 ms für Ladebalken und Logo (nur deren Rechtecke) und die Stop-Datei; Lage alle 250 ms (die Sitzung schreibt
	// phoenix-game-rotate erst, wenn der Schleier schon steht). Notbremse nach "timeout" Sekunden. Kein raise() im Takt:
	// neue Fenster legt phoenix-wm unter den Schleier ("Halten").
	QTimer tick;
	tick.setTimerType(Qt::PreciseTimer);
	QElapsedTimer leave, sinceRot;
	sinceRot.start();
	QObject::connect(&tick, &QTimer::timeout, &c, [&c, &leave, &sinceRot] {
		if (sinceRot.elapsed() >= 250) {
			sinceRot.restart();
			if (c.readRotation() != c.rot) c.relayout();
		}
		if (!leave.isValid() && !c.stopFile.isEmpty() && QFile::exists(c.stopFile)) {
			QFile::remove(c.stopFile);
			if (c.boot) {   // (das Bootbild: das Dashboard zeigt dasselbe Bild und blendet es selbst aus -- sofort gehen)
				if (!c.readyFile.isEmpty()) QFile::remove(c.readyFile);
				QCoreApplication::quit();
				return;
			}
			leave.start();
		}
		if (leave.isValid()) {   // auf den Grund abblenden (das Spiel beginnt fast immer schwarz), sanft auslaufend
			const double u = std::min(1.0, leave.elapsed() / LEAVE_MS);
			c.fade = std::pow(1 - u, 3);
			c.update();
			if (u >= 1) {
				if (!c.readyFile.isEmpty()) QFile::remove(c.readyFile);   // (Dashboard wartet darauf, dann blendet es aus)
				QCoreApplication::quit();
			}
		} else if (!c.boot) c.update(c.dirtyRect());
	});
	tick.start(c.boot ? 50 : 16);
	QTimer::singleShot(timeout * 1000, &app, &QCoreApplication::quit);
	// Prüfen ohne Bildschirm: PHOENIX_CURTAIN_SHOT=<ms>:<datei.png>[,<ms>:<datei.png>...] speichert das Fenster zu diesen
	// Zeitpunkten (QT_QPA_PLATFORM=offscreen), nach dem letzten endet das Programm
	const QStringList shots = qEnvironmentVariable("PHOENIX_CURTAIN_SHOT").split(',', Qt::SkipEmptyParts);
	for (int i = 0; i < shots.size(); i++) {
		const int ms = shots[i].section(':', 0, 0).toInt();
		const QString file = shots[i].section(':', 1);
		const bool last = i == shots.size() - 1;
		QTimer::singleShot(ms, &c, [&c, file, last] { c.grab().save(file); if (last) QCoreApplication::quit(); });
	}
	return app.exec();
}
