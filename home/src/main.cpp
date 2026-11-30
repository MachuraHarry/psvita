// NATIV Home: Startoberfläche fürs Tablet. Phase 1: Gerüst (Vollbild, Animationen, Touch, fps-Messung).
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QSurfaceFormat>
#include "system_status.h"
#include "game_library.h"
#include "gamepad_input.h"
#include "display_control.h"
#include "audio_control.h"
#include "wifi_control.h"
#include "bluetooth_control.h"
#include "console_info.h"
#include "save_manager.h"
#include "media_library.h"
#include "notification_store.h"
#include "store_client.h"
#include <QDir>
#include <QTimer>
#include <QFile>
#include <QUrl>

int main(int argc, char *argv[]) {
	// OpenGL ES über Panfrost (auf der Mali-G71 ausgereifter als PanVK); vsync, 60 Hz
	QSurfaceFormat fmt;
	fmt.setRenderableType(QSurfaceFormat::OpenGLES);
	fmt.setSwapInterval(1);
	QSurfaceFormat::setDefaultFormat(fmt);
	QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);

	QGuiApplication app(argc, argv);
	app.setApplicationName("NATIV Home");

	SystemStatus status;
	DisplayControl display;
	AudioControl audio;
	WifiControl wifi;
	BluetoothControl bluetooth;
	ConsoleInfo consoleInfo;
	// Spiele: ~/vita/games (NATIV_GAMES für Tests)
	const QString games_root = qEnvironmentVariableIsSet("NATIV_GAMES") ? qEnvironmentVariable("NATIV_GAMES") : QDir::homePath() + "/vita/games";
	GameLibrary library(games_root);
	LibraryProxy homeGames(&library, "recent");    // Startseite: zuletzt gespielt vorne
	LibraryProxy libraryView(&library, "recent");  // Bibliotheksraster: Sortierung und Suche wählbar
	SaveManager saves(games_root);
	NotificationStore notifications;   // Verlauf des Dienstes nativ-notify
	StoreClient store(games_root);
	QObject::connect(&store, &StoreClient::libraryChanged, &library, &GameLibrary::rescan);
	QTimer::singleShot(400, &store, &StoreClient::refresh);
	// Medien: NATIV_MEDIA, sonst ~/vita/media (musik, videos, bilder)
	MediaLibrary media(qEnvironmentVariableIsSet("NATIV_MEDIA") ? qEnvironmentVariable("NATIV_MEDIA") : QDir::homePath() + "/vita/media");
	QQmlApplicationEngine engine;
	engine.rootContext()->setContextProperty("systemStatus", &status);
	engine.rootContext()->setContextProperty("display", &display);
	engine.rootContext()->setContextProperty("audio", &audio);
	engine.rootContext()->setContextProperty("wifi", &wifi);
	engine.rootContext()->setContextProperty("bluetooth", &bluetooth);
	engine.rootContext()->setContextProperty("consoleInfo", &consoleInfo);
	engine.rootContext()->setContextProperty("games", &library);
	engine.rootContext()->setContextProperty("homeGames", &homeGames);
	engine.rootContext()->setContextProperty("libraryView", &libraryView);
	engine.rootContext()->setContextProperty("saves", &saves);
	engine.rootContext()->setContextProperty("media", &media);
	engine.rootContext()->setContextProperty("notifications", &notifications);
	engine.rootContext()->setContextProperty("store", &store);
	// Hintergrundmusik des Menüs: NATIV_MUSIC, sonst ~/vita/home/menu-music.mp3 (liegt nur auf dem Tablet, nicht im Repo)
	const QString music = qEnvironmentVariableIsSet("NATIV_MUSIC") ? qEnvironmentVariable("NATIV_MUSIC") : QDir::homePath() + "/vita/home/menu-music.mp3";
	engine.rootContext()->setContextProperty("menuMusic", QFile::exists(music) ? QUrl::fromLocalFile(music) : QUrl());
	// NATIV_PROBE="noglow,noshadow,nobg,notiles": Elemente zum Messen ausblenden (Entwicklung)
	engine.rootContext()->setContextProperty("probe", QString::fromUtf8(qgetenv("NATIV_PROBE")));
	QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app, [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
	engine.loadFromModule("Nativ", "Main");
	GamepadInput gamepads;   // Controller (auch das Handy-Gamepad) als Pfeile/Enter/Escape
	return app.exec();
}
