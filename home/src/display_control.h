#pragma once
// Bildschirm des SM-T510: Helligkeit über die Hintergrundbeleuchtung, Aus/An wie die Power-Taste,
// Drehung über die Datei, die auto-rotate.sh schon liest.
#include <QObject>
#include <QString>
#include <QTimer>

class DisplayControl : public QObject {
	Q_OBJECT
	Q_PROPERTY(int brightness READ brightness NOTIFY changed)
	Q_PROPERTY(int maxBrightness READ maxBrightness NOTIFY changed)
	Q_PROPERTY(bool screenOn READ screenOn NOTIFY changed)
	Q_PROPERTY(QString rotation READ rotation NOTIFY changed)
	Q_PROPERTY(QString error READ error NOTIFY changed)
	// Lage, in der das Tablet gehalten wird ("left"/"right"): auto-rotate.sh --self schreibt sie nach /tmp/phoenix-orientation,
	// X bleibt dabei hochkant und das Dashboard dreht sein Bild selbst (Main.qml)
	Q_PROPERTY(QString orientation READ orientation NOTIFY orientationChanged)
public:
	explicit DisplayControl(QObject *parent = nullptr);
	int brightness() const { return m_brightness; }
	int maxBrightness() const { return m_max; }
	bool screenOn() const { return m_brightness > 0; }
	QString rotation() const { return m_rotation; }
	QString error() const { return m_error; }
	QString orientation() const { return m_orient; }

	Q_INVOKABLE void setBrightness(int value);   // 0 schaltet aus (Touch mit aus)
	Q_INVOKABLE void screenOff();
	Q_INVOKABLE void screenWake();
	Q_INVOKABLE void setRotation(const QString &mode);
	Q_INVOKABLE void refresh();
signals:
	void changed();
	void orientationChanged();
private:
	void readNow();
	void writeBrightness(int value);
	void writePreferred(int value);
	int readPreferred() const;
	void setTouch(bool on);
	QString touchId();
	QString m_bl, m_pref, m_rotPath, m_touch, m_rotation, m_error, m_orient = "right";
	QTimer m_orientTimer;
	int m_brightness = -1, m_max = 255;
	QTimer m_timer;
};
