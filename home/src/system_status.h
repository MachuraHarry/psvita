#pragma once
// Systemzustand für die obere Leiste: Akku (Samsung-Fuel-Gauge s2mu005), Laden, WLAN-Verbindung.
// Liest /sys und /proc, aktualisiert alle paar Sekunden.
#include <QObject>
#include <QString>
#include <QTimer>

class SystemStatus : public QObject {
	Q_OBJECT
	Q_PROPERTY(int battery READ battery NOTIFY changed)
	Q_PROPERTY(bool charging READ charging NOTIFY changed)
	Q_PROPERTY(bool wifi READ wifi NOTIFY changed)
	Q_PROPERTY(QString ip READ ip NOTIFY changed)
public:
	explicit SystemStatus(QObject *parent = nullptr);
	int battery() const { return m_battery; }
	bool charging() const { return m_charging; }
	bool wifi() const { return m_wifi; }
	QString ip() const { return m_ip; }
signals:
	void changed();
private:
	void refresh();
	QTimer m_timer;
	int m_battery = -1;
	bool m_charging = false, m_wifi = false;
	QString m_ip;
};
