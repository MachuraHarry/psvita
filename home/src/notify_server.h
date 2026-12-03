#pragma once
// Benachrichtigungsdienst der Phoenix-Sitzung (phoenix-notify): Server für org.freedesktop.Notifications auf dem Sitzungsbus
// (notify-send, KDE Connect mit den Benachrichtigungen des Handys, jede Linux-App) und eigene Meldungen (Controller
// verbunden/getrennt, Akku, Laden). Jede Meldung erscheint als Toast (ToastWindow, nacheinander) und kommt in den Verlauf
// ~/vita/home/notifications.json (neueste zuerst, höchstens 60), den das Dashboard als Benachrichtigungszentrale zeigt.
// Das Dashboard ändert den Verlauf über org.phoenix.Notifications (MarkAllRead, Remove, Clear): der Dienst ist der einzige
// Schreiber der Datei. Mitgeschickte Bilder (image-data, z. B. App-Symbole vom Handy) landen als PNG in
// ~/vita/home/notify-icons/.
#include <QDBusAbstractAdaptor>
#include <QImage>
#include <QJsonArray>
#include <QObject>
#include <QQueue>
#include <QSet>
#include <QTimer>
#include <QVariantMap>

class ToastWindow;
class LevelWindow;

class NotifyServer : public QObject {
	Q_OBJECT
public:
	explicit NotifyServer(QObject *parent = nullptr);
	uint notify(const QString &app, uint replaces, const QString &icon, const QString &title, const QString &body,
	            const QVariantMap &hints, int timeout);
	void close(uint id);
	void markAllRead();
	void remove(uint id);
	void clear();
	void showLevel(const QString &kind, int percent);   // Pegelanzeige (Lautstärke, Helligkeit), nicht im Verlauf
signals:
	void NotificationClosed(uint id, uint reason);
	void ActionInvoked(uint id, const QString &key);
private:
	struct Item { uint id; QString app, title, body; QImage icon; QString iconPath; int timeout; };
	void showNext();
	void save() const;
	void load();
	void watchPads();
	void watchPower();
	QString storeIcon(const QImage &img) const;
	ToastWindow *m_toast;
	LevelWindow *m_level = nullptr;
	QQueue<Item> m_queue;
	QJsonArray m_history;   // neueste zuerst
	uint m_next = 1;
	QString m_dir;          // ~/vita/home
	QTimer m_padTimer, m_powerTimer;
	QHash<QString, QString> m_pads;   // Gerätepfad -> Name
	bool m_padsKnown = false;
	int m_lastBattery = -1, m_lowWarned = 101;
	int m_lastCharging = -1;
	int m_lastFast = -1;   // 1: Eingang über 1,5 A (Quick Charge), 0: Normal
};

// org.freedesktop.Notifications (Spezifikation 1.2): Notify, CloseNotification, GetCapabilities, GetServerInformation
class FdoNotifyAdaptor : public QDBusAbstractAdaptor {
	Q_OBJECT
	Q_CLASSINFO("D-Bus Interface", "org.freedesktop.Notifications")
public:
	explicit FdoNotifyAdaptor(NotifyServer *s);
public slots:
	QStringList GetCapabilities();
	QString GetServerInformation(QString &vendor, QString &version, QString &specVersion);
	uint Notify(const QString &app_name, uint replaces_id, const QString &app_icon, const QString &summary,
	            const QString &body, const QStringList &actions, const QVariantMap &hints, int expire_timeout);
	void CloseNotification(uint id);
signals:
	void NotificationClosed(uint id, uint reason);
	void ActionInvoked(uint id, const QString &action_key);
private:
	NotifyServer *m_s;
};

// org.phoenix.Notifications: Verwaltung des Verlaufs fürs Dashboard
class PhoenixNotifyAdaptor : public QDBusAbstractAdaptor {
	Q_OBJECT
	Q_CLASSINFO("D-Bus Interface", "org.phoenix.Notifications")
public:
	explicit PhoenixNotifyAdaptor(NotifyServer *s) : QDBusAbstractAdaptor(s), m_s(s) {}
public slots:
	void MarkAllRead() { m_s->markAllRead(); }
	void Remove(uint id) { m_s->remove(id); }
	void Clear() { m_s->clear(); }
	void ShowLevel(const QString &kind, int percent) { m_s->showLevel(kind, percent); }   // (phoenix-powerkey.py: Lautstärketasten)
private:
	NotifyServer *m_s;
};
