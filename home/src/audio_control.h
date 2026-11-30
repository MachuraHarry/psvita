#pragma once
// Ton: Lautsprecher über PulseAudio, Menümusik lokal, Spielelautstärke in der gemeinsamen settings.ini.
#include <QObject>
#include <QString>
#include <QTimer>

class AudioControl : public QObject {
	Q_OBJECT
	Q_PROPERTY(int volume READ volume NOTIFY changed)          // 0..100, Lautsprecher
	Q_PROPERTY(bool muted READ muted NOTIFY changed)
	Q_PROPERTY(qreal musicVolume READ musicVolume NOTIFY changed)   // 0..1, Menü
	Q_PROPERTY(qreal gameVolume READ gameVolume NOTIFY changed)     // 0..1, jedes Spiel beim nächsten Start
	Q_PROPERTY(QString error READ error NOTIFY changed)
public:
	explicit AudioControl(QObject *parent = nullptr);
	int volume() const { return m_volume; }
	bool muted() const { return m_muted; }
	qreal musicVolume() const { return m_music; }
	qreal gameVolume() const { return m_game; }
	QString error() const { return m_error; }

	Q_INVOKABLE void setVolume(int percent);
	Q_INVOKABLE void setMuted(bool on);
	Q_INVOKABLE void setMusicVolume(qreal v);
	Q_INVOKABLE void setGameVolume(qreal v);
	Q_INVOKABLE void refresh();
signals:
	void changed();
	void musicVolumeChanged();
private:
	void pull();
	static bool iniKey(const QString &line, const QString &key);
	void writeIni(const QString &key, const QString &value);
	QString m_musicPath, m_ini, m_error;
	int m_volume = -1;
	bool m_muted = false;
	qreal m_music = 0.35, m_game = 1.0;
	QTimer m_timer;
	bool m_hold = false;
};
