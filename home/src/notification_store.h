#pragma once
// Benachrichtigungen im Dashboard: liest den Verlauf des Dienstes (~/vita/home/notifications.json, phoenix-notify) und
// schickt Änderungen (gelesen, entfernen, leeren) sowie eigene Meldungen über den Sitzungsbus an ihn.
#include <QFileSystemWatcher>
#include <QObject>
#include <QTimer>
#include <QVariantList>

class NotificationStore : public QObject {
	Q_OBJECT
	// { id, app, title, body, icon (file-URL oder ""), when ("vor 5 Min."), read }
	Q_PROPERTY(QVariantList items READ items NOTIFY changed)
	Q_PROPERTY(int unread READ unread NOTIFY changed)
public:
	explicit NotificationStore(QObject *parent = nullptr);
	QVariantList items() const { return m_items; }
	int unread() const { return m_unread; }
	Q_INVOKABLE void markAllRead();
	Q_INVOKABLE void remove(int id);
	Q_INVOKABLE void clear();
	// eine Meldung an den Dienst (erscheint als Toast und im Verlauf)
	Q_INVOKABLE void send(const QString &title, const QString &body, const QString &app = QStringLiteral("Phoenix"), const QString &iconPath = {});
	Q_INVOKABLE void reload();
signals:
	void changed();
private:
	void call(const QString &method, const QVariantList &args = {});
	QString m_path;
	QVariantList m_items;
	int m_unread = 0;
	QFileSystemWatcher m_watch;
	QTimer m_tick;   // "vor x Min." auffrischen, und falls der Wächter eine ersetzte Datei verpasst
};
