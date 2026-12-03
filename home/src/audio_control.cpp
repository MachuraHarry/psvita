#include "audio_control.h"
#include "console_proc.h"
#include <QDir>
#include <QFile>
#include <QRegularExpression>

static QString configFile(const QString &cfg, const QString &name) {
	const QString neu = cfg + "/phoenix-" + name;
	if (QFile::exists(neu)) return neu;
	const QString alt = cfg + "/nativ-" + name;
	if (QFile::exists(alt)) return alt;
	return neu;
}

AudioControl::AudioControl(QObject *parent) : QObject(parent) {
	const QString cfg = QDir::homePath() + "/.config";
	QDir().mkpath(cfg);
	m_musicPath = configFile(cfg, "music");
	m_ini = QDir::homePath() + "/vita/home/settings.ini";
	QFile mf(m_musicPath);
	if (mf.open(QIODevice::ReadOnly)) {
		bool ok = false;
		const double v = QString::fromUtf8(mf.readLine()).trimmed().toDouble(&ok);
		if (ok && v >= 0 && v <= 1) m_music = v;
	}
	connect(&m_timer, &QTimer::timeout, this, &AudioControl::pull);
	if (!qgetenv("PHOENIX_PROBE").contains("noaudiopoll")) m_timer.start(2000);
	pull();
}

bool AudioControl::iniKey(const QString &line, const QString &key) {
	QString t = line.trimmed();
	if (!t.startsWith(key)) return false;
	return t.mid(key.size()).trimmed().startsWith('=');
}

void AudioControl::writeIni(const QString &key, const QString &value) {
	QFile f(m_ini);
	QStringList lines;
	if (f.open(QIODevice::ReadOnly)) {
		while (!f.atEnd()) lines << QString::fromUtf8(f.readLine());
		f.close();
	}
	bool found = false;
	for (int i = 0; i < lines.size(); i++) {
		if (!iniKey(lines[i], key)) continue;
		lines[i] = key + " = " + value + "\n";
		found = true;
	}
	if (!found) lines << key + " = " + value + "\n";
	if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) return;
	for (const QString &l : lines) f.write(l.toUtf8());
}

void AudioControl::pull() {
	if (m_hold) return;
	runCmd(this, "pactl", {"get-sink-volume", "@DEFAULT_SINK@"}, [this](int code, const QString &out, const QString &) {
		if (code != 0) return;
		const auto m = QRegularExpression(R"(/\s*(\d+)%)").match(out);
		if (!m.hasMatch()) return;
		const int v = m.captured(1).toInt();
		if (v == m_volume) return;
		m_volume = v;
		emit changed();
	});
	runCmd(this, "pactl", {"get-sink-mute", "@DEFAULT_SINK@"}, [this](int code, const QString &out, const QString &) {
		if (code != 0) return;
		const bool muted = out.contains("yes");
		if (muted == m_muted) return;
		m_muted = muted;
		emit changed();
	});
	QFile ini(m_ini);
	if (ini.open(QIODevice::ReadOnly)) {
		while (!ini.atEnd()) {
			const QString line = QString::fromUtf8(ini.readLine());
			if (!iniKey(line, "volume")) continue;
			const QString v = line.section('=', 1).trimmed();
			bool ok = false;
			const double g = v.toDouble(&ok);
			if (ok && qAbs(g - m_game) > 0.001) { m_game = qBound(0.0, g, 1.0); emit changed(); }
		}
	}
}

void AudioControl::setVolume(int percent) {
	percent = qBound(0, percent, 100);
	m_volume = percent;
	m_hold = true;
	emit changed();
	runCmd(this, "pactl", {"set-sink-volume", "@DEFAULT_SINK@", QString::number(percent) + "%"}, [this](int code, const QString &, const QString &err) {
		m_hold = false;
		if (code != 0) { m_error = cmdError(err, "Lautstärke nicht gesetzt"); emit changed(); }
		else if (!m_error.isEmpty()) { m_error.clear(); emit changed(); }
	});
}

void AudioControl::setMuted(bool on) {
	m_muted = on;
	emit changed();
	runCmd(this, "pactl", {"set-sink-mute", "@DEFAULT_SINK@", on ? "1" : "0"}, [this](int code, const QString &, const QString &err) {
		if (code != 0) { m_error = cmdError(err, "Stumm nicht gesetzt"); emit changed(); }
	});
}

void AudioControl::setMusicVolume(qreal v) {
	m_music = qBound(0.0, v, 1.0);
	QFile f(m_musicPath);
	if (f.open(QIODevice::WriteOnly | QIODevice::Truncate))
		f.write(QByteArray::number(m_music, 'f', 2) + "\n");
	emit musicVolumeChanged();
	emit changed();
}

void AudioControl::setGameVolume(qreal v) {
	m_game = qBound(0.0, v, 1.0);
	writeIni("volume", QString::number(m_game, 'f', 2));
	emit changed();
}

void AudioControl::refresh() { pull(); }
