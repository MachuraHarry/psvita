#include "notification_store.h"
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QUrl>

NotificationStore::NotificationStore(QObject *parent) : QObject(parent) {
	const QString dir = QDir::homePath() + "/vita/home";
	QDir().mkpath(dir);
	m_path = dir + "/notifications.json";
	// den Ordner beobachten: der Dienst ersetzt die Datei (tmp + rename), ein Dateiwächter verlöre sie dabei
	m_watch.addPath(dir);
	connect(&m_watch, &QFileSystemWatcher::directoryChanged, this, &NotificationStore::reload);
	connect(&m_tick, &QTimer::timeout, this, &NotificationStore::reload);
	m_tick.start(30000);
	reload();
}

static QString ago(const QDateTime &t) {
	if (!t.isValid()) return {};
	const qint64 s = t.secsTo(QDateTime::currentDateTime());
	if (s < 60) return QStringLiteral("gerade eben");
	if (s < 3600) return QStringLiteral("vor %1 Min.").arg(s / 60);
	if (s < 86400) return QStringLiteral("vor %1 Std.").arg(s / 3600);
	if (s < 2 * 86400) return QStringLiteral("gestern");
	return t.toString("dd.MM.  HH:mm");
}

void NotificationStore::reload() {
	QFile f(m_path);
	QVariantList items;
	int unread = 0;
	if (f.open(QIODevice::ReadOnly)) {
		for (const auto &v : QJsonDocument::fromJson(f.readAll()).array()) {
			const QJsonObject o = v.toObject();
			const bool read = o.value("read").toBool();
			if (!read) unread++;
			const QString icon = o.value("icon").toString();
			items << QVariantMap { { "id", int(o.value("id").toDouble()) }, { "app", o.value("app").toString() },
			                       { "title", o.value("title").toString() }, { "body", o.value("body").toString() },
			                       { "icon", icon.isEmpty() || !QFileInfo::exists(icon) ? QString() : QUrl::fromLocalFile(icon).toString() },
			                       { "when", ago(QDateTime::fromString(o.value("time").toString(), Qt::ISODate)) }, { "read", read } };
		}
	}
	if (items == m_items && unread == m_unread) return;
	m_items = items;
	m_unread = unread;
	emit changed();
}

void NotificationStore::call(const QString &method, const QVariantList &args) {
	QDBusMessage m = QDBusMessage::createMethodCall("org.freedesktop.Notifications", "/org/freedesktop/Notifications",
	                                                "org.phoenix.Notifications", method);
	m.setArguments(args);
	QDBusConnection::sessionBus().send(m);   // (ohne auf die Antwort zu warten)
}

void NotificationStore::markAllRead() { if (m_unread) call("MarkAllRead"); }
void NotificationStore::remove(int id) { call("Remove", { QVariant::fromValue(uint(id)) }); }
void NotificationStore::clear() { call("Clear"); }

void NotificationStore::send(const QString &title, const QString &body, const QString &app, const QString &iconPath) {
	QDBusMessage m = QDBusMessage::createMethodCall("org.freedesktop.Notifications", "/org/freedesktop/Notifications",
	                                                "org.freedesktop.Notifications", "Notify");
	m.setArguments({ app, QVariant::fromValue(uint(0)), iconPath, title, body, QStringList(), QVariantMap(), int(5000) });
	QDBusConnection::sessionBus().send(m);   // (ohne auf die Antwort zu warten)
}
