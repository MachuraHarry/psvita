// Phoenix: Startoberfläche fürs Tablet. Phase 1: Gerüst (Vollbild, Animationen, Touch, fps-Messung).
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
#include "frame_pacer.h"
#include <QDir>
#include <QFontDatabase>
#include <QTimer>
#include <QFile>
#include <QUrl>
#include <QKeyEvent>
#include <QMetaEnum>
#include <QImage>

// Entwicklung: Tasten nachspielen und Bildschirmfotos speichern, ohne Controller und Bildschirm (auch offscreen).
//   PHOENIX_KEYS="1500:Right,1800:Down,2400:Return"   (ms seit Start: Taste; Namen wie Qt::Key_<Name>)
//   PHOENIX_SHOT="/pfad/a.png:2000,/pfad/b.png:3000"  (Fenster nach ms als PNG); PHOENIX_QUIT=<ms> beendet danach
// Ist die neue Variable leer, gilt der alte Name NATIV_*.
static QString envOr(const char *neu, const char *alt) {
	const QByteArray n = qgetenv(neu);
	if (!n.isEmpty()) return QString::fromUtf8(n);
	return QString::fromUtf8(qgetenv(alt));
}
static void devAutomation(QQmlApplicationEngine &engine) {
	QQuickWindow *win = engine.rootObjects().isEmpty() ? nullptr : qobject_cast<QQuickWindow *>(engine.rootObjects().first());
	if (!win) return;
	const QMetaEnum keys = QMetaEnum::fromType<Qt::Key>();
	for (const QString &item : envOr("PHOENIX_KEYS", "NATIV_KEYS").split(',', Qt::SkipEmptyParts)) {
		const QStringList p = item.split(':');
		if (p.size() != 2) continue;
		bool ok = false;
		const int key = keys.keyToValue(("Key_" + p[1].trimmed()).toLatin1(), &ok);
		if (!ok) { qWarning("PHOENIX_KEYS: unbekannte Taste %s", qPrintable(p[1])); continue; }
		QTimer::singleShot(p[0].toInt(), win, [win, key] {
			QKeyEvent down(QEvent::KeyPress, key, Qt::NoModifier), up(QEvent::KeyRelease, key, Qt::NoModifier);
			QCoreApplication::sendEvent(win, &down);
			QCoreApplication::sendEvent(win, &up);
		});
	}
	for (const QString &item : envOr("PHOENIX_SHOT", "NATIV_SHOT").split(',', Qt::SkipEmptyParts)) {
		const int c = item.lastIndexOf(':');
		if (c <= 0) continue;
		const QString path = item.left(c);
		QTimer::singleShot(item.mid(c + 1).toInt(), win, [win, path] { win->grabWindow().save(path); });
	}
	const QString quit = envOr("PHOENIX_QUIT", "NATIV_QUIT");
	if (!quit.isEmpty())
		QTimer::singleShot(quit.toInt(), qApp, &QCoreApplication::quit);
}

int main(int argc, char *argv[]) {
	// OpenGL ES über Panfrost (auf der Mali-G71 ausgereifter als PanVK); vsync, 60 Hz
	QSurfaceFormat fmt;
	fmt.setRenderableType(QSurfaceFormat::OpenGLES);
	fmt.setSwapInterval(1);
	QSurfaceFormat::setDefaultFormat(fmt);
	QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);

	// Kein Sammel-Atlas für kleine Bilder: jedes nachgeladene Symbol schreibt sonst in die 2048er-Atlas-Textur, und Panfrost
	// kopiert dafür die ganze Textur um, solange sie noch gezeichnet wird -- 50-100 ms Stillstand je Wechsel (gemessen
	// 2026-12-03, Mali-G71). Einzelne Texturen kosten ein paar Zeichenaufrufe mehr und sonst nichts.
	if (!qEnvironmentVariableIsSet("QSG_ATLAS_SIZE_LIMIT")) qputenv("QSG_ATLAS_SIZE_LIMIT", "1");
	QGuiApplication app(argc, argv);
	app.setApplicationName("Phoenix System");
	// Noto Sans aus dem Programm (Light, Regular, Medium, Bold): sonst fiele das Tablet auf DejaVu Sans zurück
	for (const char *w : { "Light", "Regular", "Medium", "Bold" })
		QFontDatabase::addApplicationFont(QStringLiteral(":/fonts/NotoSans-%1.ttf").arg(QLatin1String(w)));
	QFont base(QStringLiteral("Noto Sans"));
	base.setHintingPreference(QFont::PreferNoHinting);
	app.setFont(base);

	SystemStatus status;
	DisplayControl display;
	AudioControl audio;
	WifiControl wifi;
	BluetoothControl bluetooth;
	ConsoleInfo consoleInfo;
	// Spiele: ~/vita/games (PHOENIX_GAMES für Tests, sonst NATIV_GAMES)
	const QString gamesEnv = envOr("PHOENIX_GAMES", "NATIV_GAMES");
	const QString games_root = gamesEnv.isEmpty() ? QDir::homePath() + "/vita/games" : gamesEnv;
	GameLibrary library(games_root);
	LibraryProxy homeGames(&library, "recent");    // Startseite: zuletzt gespielt vorne
	HomeRowModel homeRow(&homeGames);                // Kachelreihe: Store-Kachel, Spiele, Bibliothek-Kachel
	LibraryProxy libraryView(&library, "recent");  // Bibliotheksraster: Sortierung und Suche wählbar
	SaveManager saves(games_root);
	NotificationStore notifications;   // Verlauf des Dienstes phoenix-notify
	StoreClient store(games_root);
	QObject::connect(&store, &StoreClient::libraryChanged, &library, &GameLibrary::rescan);
	QTimer::singleShot(400, &store, &StoreClient::refresh);
	// Medien: PHOENIX_MEDIA, sonst NATIV_MEDIA, sonst ~/vita/media (musik, videos, bilder)
	const QString mediaEnv = envOr("PHOENIX_MEDIA", "NATIV_MEDIA");
	MediaLibrary media(mediaEnv.isEmpty() ? QDir::homePath() + "/vita/media" : mediaEnv);
	QQmlApplicationEngine engine;
	engine.rootContext()->setContextProperty("systemStatus", &status);
	engine.rootContext()->setContextProperty("display", &display);
	engine.rootContext()->setContextProperty("audio", &audio);
	engine.rootContext()->setContextProperty("wifi", &wifi);
	engine.rootContext()->setContextProperty("bluetooth", &bluetooth);
	engine.rootContext()->setContextProperty("consoleInfo", &consoleInfo);
	engine.rootContext()->setContextProperty("games", &library);
	engine.rootContext()->setContextProperty("homeGames", &homeGames);
	engine.rootContext()->setContextProperty("homeRow", &homeRow);
	engine.rootContext()->setContextProperty("libraryView", &libraryView);
	engine.rootContext()->setContextProperty("saves", &saves);
	engine.rootContext()->setContextProperty("media", &media);
	engine.rootContext()->setContextProperty("notifications", &notifications);
	engine.rootContext()->setContextProperty("store", &store);
	FramePacer pacer;   // Bildrate im Leerlauf (frame_pacer.h)
	pacer.setIdleFps(consoleInfo.gameSetting("phoenix_idle_fps", "20").toInt());
	engine.rootContext()->setContextProperty("pacer", &pacer);
	// Hintergrundmusik des Menüs: PHOENIX_MUSIC, sonst NATIV_MUSIC, sonst ~/vita/home/menu-music.mp3 (liegt nur auf dem Tablet, nicht im Repo)
	const QString musicEnv = envOr("PHOENIX_MUSIC", "NATIV_MUSIC");
	const QString music = musicEnv.isEmpty() ? QDir::homePath() + "/vita/home/menu-music.mp3" : musicEnv;
	engine.rootContext()->setContextProperty("menuMusic", QFile::exists(music) ? QUrl::fromLocalFile(music) : QUrl());
	// PHOENIX_PROBE="noglow,noshadow,nobg,notiles": Elemente zum Messen ausblenden (Entwicklung)
	engine.rootContext()->setContextProperty("probe", envOr("PHOENIX_PROBE", "NATIV_PROBE"));
	QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app, [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
	engine.loadFromModule("Phoenix", "Main");
	if (QQuickWindow *w = engine.rootObjects().isEmpty() ? nullptr : qobject_cast<QQuickWindow *>(engine.rootObjects().first())) pacer.attach(w);
	GamepadInput gamepads;   // Controller (auch das Handy-Gamepad) als Pfeile/Enter/Escape
	devAutomation(engine);
	return app.exec();
}
