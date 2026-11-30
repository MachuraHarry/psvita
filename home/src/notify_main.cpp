// phoenix-notify: Benachrichtigungsdienst der Phoenix-Sitzung (Toasts wie bei der PS5, auch über Spielen; Verlauf fürs
// Dashboard). Startet aus ~/.local/bin/phoenix-session; Test:  notify-send "Titel" "Text"
#include "notify_server.h"
#include <QApplication>
#include <QDBusConnection>
#include <QFontDatabase>
#include <cstdio>

int main(int argc, char *argv[]) {
	QApplication app(argc, argv);
	app.setApplicationName("phoenix-notify");
	app.setQuitOnLastWindowClosed(false);
	// Noto Sans aus dem Programm (das Tablet hat sie nicht, sonst zeichnet der Toast in DejaVu Sans)
	QFontDatabase::addApplicationFont(QStringLiteral(":/fonts/NotoSans-Regular.ttf"));
	QFontDatabase::addApplicationFont(QStringLiteral(":/fonts/NotoSans-Medium.ttf"));
	QDBusConnection bus = QDBusConnection::sessionBus();
	if (!bus.isConnected()) { fprintf(stderr, "phoenix-notify: kein Sitzungsbus\n"); return 1; }
	auto *server = new NotifyServer;
	new FdoNotifyAdaptor(server);
	new PhoenixNotifyAdaptor(server);
	if (!bus.registerObject("/org/freedesktop/Notifications", server)) { fprintf(stderr, "phoenix-notify: Objekt nicht registrierbar\n"); return 1; }
	// (ein anderer Dienst hält den Namen schon, z. B. unter XFCE: dann nicht starten)
	if (!bus.registerService("org.freedesktop.Notifications")) { fprintf(stderr, "phoenix-notify: org.freedesktop.Notifications ist belegt\n"); return 1; }
	fprintf(stderr, "phoenix-notify: bereit\n");
	return app.exec();
}
