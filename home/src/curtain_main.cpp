// phoenix-curtain: schwarzer "Vorhang" über allem für die Übergänge Dashboard <-> Spiel (wie bei der PS5 ohne sichtbaren
// Fensterwechsel). Das Dashboard öffnet ihn am Ende seiner Startanimation mit demselben Bild (Spiel-Icon und Titel in der
// Mitte, dazu pulsierende Ladepunkte) und schließt sich erst, wenn der Vorhang steht (--ready-file). Dahinter dreht die
// Sitzung den Bildschirm, das Spielfenster entsteht; der Vorhang geht, sobald die Stop-Datei auftaucht (home/session.sh
// legt sie an, wenn das Spiel seine ersten Bilder ausgibt; das Dashboard nach seinem ersten Bild).
//
//   phoenix-curtain [--boot] [--image <png>] [--game-icon <png>] [--game-title <text>]
//                 [--ready-file <pfad>] [--stop-file <pfad>] [--timeout <s>]
// (nicht --icon/--title: die nimmt QApplication selbst als -icon/-title für sich und entfernt sie)
// --boot zeigt --image im Vollbild, ohne Ladepunkte: dasselbe Standbild wie auf dem Framebuffer.
// Das Dashboard blendet es aus, sobald sein erstes Bild draußen ist.
//
// Drehung: wie die Toasts (toast_window.cpp) -- steht X hochkant und gibt es /tmp/phoenix-game-rotate, wird das Bild
// gedreht gezeichnet. Ändert sich die Bildschirmgröße (xrandr dahinter), passt sich das Fenster sofort an.
#include <QApplication>
#include <QFile>
#include <QFont>
#include <QImage>
#include <QPainter>
#include <QPainterPath>
#include <QProcess>
#include <QScreen>
#include <QTimer>
#include <QWidget>
#include <csignal>
#include <cmath>

static const QColor BG("#070201");

class Curtain : public QWidget {
public:
	QImage icon, splash;
	QString title, readyFile, stopFile;
	bool boot = false;
	bool readyWritten = false;
	double phase = 0;
	double fade = 1.0;   // Deckkraft des Inhalts: geht beim Wegnehmen auf 0 (Spielstart: von der Karte auf Schwarz)
	Curtain() {
		setWindowFlags(Qt::Tool | Qt::FramelessWindowHint | Qt::WindowStaysOnTopHint | Qt::X11BypassWindowManagerHint |
		               Qt::WindowDoesNotAcceptFocus);
		setAttribute(Qt::WA_ShowWithoutActivating);
		setAttribute(Qt::WA_OpaquePaintEvent);
		setCursor(Qt::BlankCursor);
	}
	void fit() {
		QScreen *s = QGuiApplication::primaryScreen();
		setGeometry(s ? s->geometry() : QRect(0, 0, 1920, 1200));
		update();
	}
	int rotation() const {   // 0, -90 (left), 90 (right): wie das Spiel sein Bild dreht
		if (width() >= height()) return 0;
		// X steht hochkant: wie das Spiel dreht (phoenix-game-rotate), sonst die Lage des Tablets (auto-rotate.sh --self),
		// sonst "right" -- wie das Bootbild beim Bootloader, 90° im Uhrzeigersinn
		QByteArray r;
		for (const char *path : { "/tmp/phoenix-game-rotate", "/tmp/phoenix-orientation" }) {
			QFile f(path);
			if (f.open(QIODevice::ReadOnly)) { r = f.readAll().trimmed(); if (r == "left" || r == "right") break; }
		}
		if (r != "left" && r != "right") r = "right";
		return r == "left" ? -90 : r == "right" ? 90 : 0;
	}
protected:
	void paintEvent(QPaintEvent *) override {
		QPainter p(this);
		p.fillRect(rect(), BG);
		p.setRenderHint(QPainter::Antialiasing);
		p.setRenderHint(QPainter::SmoothPixmapTransform);
		// in "Spielerkoordinaten" zeichnen (quer, 1920x1200 wie das Dashboard), gedreht wenn nötig
		const int rot = rotation();
		const double lw = rot ? height() : width(), lh = rot ? width() : height();
		if (rot == -90) { p.translate(0, height()); p.rotate(-90); }
		else if (rot == 90) { p.translate(width(), 0); p.rotate(90); }
		const double k = lh / 1200.0;   // (Raster des Dashboards)
		p.setOpacity(fade);
		if (boot) {   // Vollbild, dieselben Pixel wie die PNG auf dem Framebuffer
			if (!splash.isNull()) p.drawImage(QRectF(0, 0, lw, lh), splash);
		} else {
			if (!icon.isNull()) {   // dieselbe Lage wie das Ende der Startanimation im Dashboard (Main.qml launchAnim)
				const QRectF ir((lw - 300 * k) / 2, (lh - 300 * k) / 2 - 60 * k, 300 * k, 300 * k);
				p.drawImage(ir, icon);
			}
			if (!title.isEmpty()) {
				QFont f("Noto Sans"); f.setPixelSize(int(44 * k)); f.setWeight(QFont::Light);
				p.setFont(f); p.setPen(QColor("#fff6ee"));
				p.drawText(QRectF(0, lh / 2 + 150 * k, lw, 70 * k), Qt::AlignHCenter | Qt::AlignTop, title);
			}
			// Ladepunkte unten rechts (PS5): drei Punkte, die nacheinander aufleuchten
			for (int i = 0; i < 3; i++) {
				const double a = 0.25 + 0.75 * std::pow(std::max(0.0, std::sin(phase - i * 0.7)), 2.0);
				p.setPen(Qt::NoPen);
				p.setBrush(QColor(242, 246, 255, int(255 * a)));
				p.drawEllipse(QPointF(lw - (130 - i * 30) * k, lh - 90 * k), 7 * k, 7 * k);
			}
		}
		if (!readyWritten && !readyFile.isEmpty()) {   // das erste Bild ist gezeichnet: der Vorhang steht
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
		else if (s == "--ready-file") c.readyFile = next();
		else if (s == "--stop-file") c.stopFile = next();
		else if (s == "--timeout") timeout = next().toInt();
	}
	if (timeout < 0) timeout = c.boot ? 120 : 25;
	if (!c.readyFile.isEmpty()) QFile::remove(c.readyFile);
	if (!c.stopFile.isEmpty()) QFile::remove(c.stopFile);
	if (!c.icon.isNull()) c.icon = c.icon.scaled(600, 600, Qt::KeepAspectRatio, Qt::SmoothTransformation);
	std::signal(SIGTERM, [](int) { QCoreApplication::quit(); });
	// beim Gehen "Halten" des Fenstermanagers wegnehmen (phoenix-wm --hold 0): dahinter entstandene Fenster dürfen nach oben
	const QString wm = QCoreApplication::applicationDirPath() + "/phoenix-wm";
	QObject::connect(&app, &QCoreApplication::aboutToQuit, [wm] { if (QFile::exists(wm)) QProcess::execute(wm, {"--hold", "0"}); });
	c.fit();
	c.show();
	c.raise();
	if (QScreen *s = QGuiApplication::primaryScreen())
		QObject::connect(s, &QScreen::geometryChanged, &c, [&c] { c.fit(); c.raise(); });
	// Ladepunkte und Stop-Datei (alle 50 ms); Notbremse nach "timeout" Sekunden. Kein raise() mehr im Takt: neue Fenster
	// legt phoenix-wm unter den Vorhang ("Halten"), statt dass er sich ständig nach oben holen muss
	QTimer tick;
	bool leaving = false;
	QObject::connect(&tick, &QTimer::timeout, &c, [&c, &leaving] {
		c.phase += 0.25;
		if (leaving) c.fade = std::max(0.0, c.fade - 0.2);   // (250 ms auf den Hintergrund: das Spiel beginnt fast immer schwarz)
		c.update();
		if (!leaving && !c.stopFile.isEmpty() && QFile::exists(c.stopFile)) {
			QFile::remove(c.stopFile);
			if (c.boot) {   // (das Bootbild: das Dashboard zeigt dasselbe Bild und blendet es selbst aus -- sofort gehen, nicht abblenden)
				if (!c.readyFile.isEmpty()) QFile::remove(c.readyFile);
				QCoreApplication::quit();
				return;
			}
			leaving = true;
		}
		if (leaving && c.fade <= 0) {
			if (!c.readyFile.isEmpty()) QFile::remove(c.readyFile);   // (Dashboard wartet darauf, dann blendet es aus)
			QCoreApplication::quit();
		}
	});
	tick.start(50);
	QTimer::singleShot(timeout * 1000, &app, &QCoreApplication::quit);
	return app.exec();
}
