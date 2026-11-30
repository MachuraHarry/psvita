#pragma once
// WLAN über NetworkManager (nmcli). Die Phoenix-Sitzung ist die aktive Sitzung, deshalb darf sie suchen und verbinden.
#include <QObject>
#include <QStringList>
#include <QVariantList>
#include <QTimer>

class WifiControl : public QObject {
	Q_OBJECT
	Q_PROPERTY(bool enabled READ enabled NOTIFY changed)
	Q_PROPERTY(bool busy READ busy NOTIFY changed)
	Q_PROPERTY(QString active READ active NOTIFY changed)
	Q_PROPERTY(QString message READ message NOTIFY changed)
	Q_PROPERTY(QString error READ error NOTIFY changed)
	Q_PROPERTY(QVariantList networks READ networks NOTIFY changed)
public:
	explicit WifiControl(QObject *parent = nullptr);
	bool enabled() const { return m_enabled; }
	bool busy() const { return m_busy; }
	QString active() const { return m_active; }
	QString message() const { return m_message; }
	QString error() const { return m_error; }
	QVariantList networks() const { return m_networks; }

	Q_INVOKABLE void refresh();
	Q_INVOKABLE void scan();
	Q_INVOKABLE void setEnabled(bool on);
	Q_INVOKABLE void connectNetwork(const QString &ssid, const QString &password);
	Q_INVOKABLE void disconnectNetwork();
	Q_INVOKABLE void forget(const QString &ssid);
signals:
	void changed();
private:
	static QStringList splitColon(const QString &line);
	void applyList(const QString &out);
	void note(const QString &message, const QString &error, bool busy);
	bool m_enabled = false, m_busy = false;
	QString m_active, m_message, m_error;
	QVariantList m_networks;
	QStringList m_saved;
	QTimer m_timer;
};
