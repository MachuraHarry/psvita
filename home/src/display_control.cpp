#include "display_control.h"
#include "console_proc.h"
#include <QDir>
#include <QFile>
#include <QProcess>

static const char *kModes[] = {"landscape", "auto", "left", "right", "normal", "inverted", nullptr};

static QString readLine(const QString &path) {
	QFile f(path);
	if (!f.open(QIODevice::ReadOnly)) return {};
	return QString::fromUtf8(f.readLine()).trimmed();
}

static QString configFile(const QString &cfg, const QString &name) {
	const QString neu = cfg + "/phoenix-" + name;
	if (QFile::exists(neu)) return neu;
	const QString alt = cfg + "/nativ-" + name;
	if (QFile::exists(alt)) return alt;
	return neu;
}

DisplayControl::DisplayControl(QObject *parent) : QObject(parent) {
	const QString cfg = QDir::homePath() + "/.config";
	QDir().mkpath(cfg);
	m_pref = configFile(cfg, "brightness");
	m_rotPath = configFile(cfg, "rotation");
	const QDir bl("/sys/class/backlight");
	for (const QString &n : bl.entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
		const QString p = bl.filePath(n + "/brightness");
		if (QFile::exists(p)) { m_bl = p; break; }
	}
	connect(&m_timer, &QTimer::timeout, this, &DisplayControl::readNow);
	m_timer.start(1000);
	auto readOrient = [this] {
		const QString o = readLine("/tmp/phoenix-orientation");
		if ((o == "left" || o == "right") && o != m_orient) { m_orient = o; emit orientationChanged(); }
	};
	connect(&m_orientTimer, &QTimer::timeout, this, readOrient);
	m_orientTimer.start(250);
	readOrient();
	readNow();
	if (m_brightness > 0 && readPreferred() <= 0) writePreferred(m_brightness);
	touchId();
}

void DisplayControl::readNow() {
	if (m_bl.isEmpty()) {
		if (m_error.isEmpty()) { m_error = "Keine Hintergrundbeleuchtung"; emit changed(); }
		return;
	}
	const int b = readLine(m_bl).toInt();
	const int mx = readLine(m_bl.left(m_bl.lastIndexOf('/')) + "/max_brightness").toInt();
	QString rot = readLine(m_rotPath);
	if (rot.isEmpty()) rot = "landscape";
	if (b == m_brightness && (mx <= 0 || mx == m_max) && rot == m_rotation) return;
	m_brightness = b;
	if (mx > 0) m_max = mx;
	m_rotation = rot;
	emit changed();
}

void DisplayControl::writeBrightness(int value) {
	QFile f(m_bl);
	if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
		m_error = "Helligkeit lässt sich nicht schreiben";
		emit changed();
		return;
	}
	f.write(QByteArray::number(value));
	f.close();
	if (m_error.size()) { m_error.clear(); }
	m_brightness = value;
	emit changed();
}

void DisplayControl::writePreferred(int value) {
	if (value < 1) return;
	QFile f(m_pref);
	if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) f.write(QByteArray::number(value) + "\n");
}

int DisplayControl::readPreferred() const {
	bool ok = false;
	const int v = readLine(m_pref).toInt(&ok);
	return ok && v > 0 ? v : 0;
}

QString DisplayControl::touchId() {
	if (!m_touch.isEmpty()) return m_touch;
	QProcess p;
	p.start("xinput", {"list", "--id-only", "pointer:fts1ba90a"});
	if (p.waitForFinished(2000)) m_touch = QString::fromUtf8(p.readAllStandardOutput()).trimmed();
	return m_touch;
}

void DisplayControl::setTouch(bool on) {
	const QString id = touchId();
	if (id.isEmpty()) return;
	runCmd(this, "xinput", {on ? "enable" : "disable", id}, [](int, const QString &, const QString &) {});
}

void DisplayControl::setBrightness(int value) {
	if (m_bl.isEmpty()) return;
	if (value < 0) value = 0;
	if (value > m_max) value = m_max;
	if (value == 0) { screenOff(); return; }
	writePreferred(value);
	writeBrightness(value);
	if (m_brightness > 0) setTouch(true);
}

void DisplayControl::screenOff() {
	if (m_bl.isEmpty()) return;
	const int cur = readLine(m_bl).toInt();
	if (cur > 0) writePreferred(cur);
	writeBrightness(0);
	setTouch(false);
}

void DisplayControl::screenWake() {
	int v = readPreferred();
	if (v <= 0) v = 120;
	if (v > m_max) v = m_max;
	writeBrightness(v);
	setTouch(true);
}

void DisplayControl::setRotation(const QString &mode) {
	bool known = false;
	for (int i = 0; kModes[i]; i++) if (mode == kModes[i]) known = true;
	if (!known) return;
	QFile f(m_rotPath);
	if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) return;
	f.write(mode.toUtf8() + "\n");
	m_rotation = mode;
	emit changed();
}

void DisplayControl::refresh() { readNow(); }
