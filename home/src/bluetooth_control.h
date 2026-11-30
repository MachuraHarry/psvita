#pragma once
// Bluetooth über bluetoothctl. Der Adapter heißt danach Phoenix. Koppeln nutzt einen Agenten ohne PIN-Eingabe
// (Gamepad). Ein Gerät, das eine PIN will, meldet den Fehler im Text.
#include <QObject>
#include <QVariantList>
#include <QTimer>
#include <memory>

class BluetoothControl : public QObject {
	Q_OBJECT
	Q_PROPERTY(bool powered READ powered NOTIFY changed)
	Q_PROPERTY(bool discoverable READ discoverable NOTIFY changed)
	Q_PROPERTY(bool scanning READ scanning NOTIFY changed)
	Q_PROPERTY(bool busy READ busy NOTIFY changed)
	Q_PROPERTY(QString alias READ alias NOTIFY changed)
	Q_PROPERTY(QString message READ message NOTIFY changed)
	Q_PROPERTY(QString error READ error NOTIFY changed)
	Q_PROPERTY(QVariantList devices READ devices NOTIFY changed)
public:
	explicit BluetoothControl(QObject *parent = nullptr);
	bool powered() const { return m_powered; }
	bool discoverable() const { return m_discoverable; }
	bool scanning() const { return m_scanning; }
	bool busy() const { return m_busy; }
	QString alias() const { return m_alias; }
	QString message() const { return m_message; }
	QString error() const { return m_error; }
	QVariantList devices() const { return m_devices; }

	Q_INVOKABLE void refresh();
	Q_INVOKABLE void setPowered(bool on);
	Q_INVOKABLE void setDiscoverable(bool on);
	Q_INVOKABLE void scan();
	Q_INVOKABLE void pair(const QString &address);
	Q_INVOKABLE void connectDevice(const QString &address);
	Q_INVOKABLE void disconnectDevice(const QString &address);
	Q_INVOKABLE void removeDevice(const QString &address);
signals:
	void changed();
private:
	void note(const QString &message, const QString &error, bool busy);
	void loadInfo(int gen, const QString &address, const QString &name,
	              const std::shared_ptr<int> &left, const std::shared_ptr<QVariantList> &acc);
	bool m_powered = false, m_discoverable = false, m_scanning = false, m_busy = false, m_aliasSet = false;
	QString m_alias, m_message, m_error;
	QVariantList m_devices;
	QTimer m_timer;
	int m_gen = 0;
};
