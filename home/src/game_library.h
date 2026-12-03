#pragma once
// Die Spielebibliothek: jeder Ordner unter ~/vita/games/<TITEL-ID>/ mit einem Startskript ist ein Spiel.
// Titel und Version aus fs/app0/sce_sys/param.sfo, Bilder aus sce_sys (icon0.png, pic0.png, LiveArea-Hintergrund),
// eigene Daten (zuletzt gespielt, Spielzeit) in ~/vita/library.json. Neue oder entfernte Spiele werden über einen
// Ordnerwächter erkannt (vita-native.sh auf dem Laptop schiebt sie herüber).
#include <QAbstractListModel>
#include <QSortFilterProxyModel>
#include <QDateTime>
#include <QFileSystemWatcher>
#include <QTimer>
#include <QUrl>
#include <QVariant>
#include <QVector>

struct GameEntry {
	QString id, title, version, dir;
	QUrl icon, background;
	QVariantList media;   // Hub-Bilder, beim Einlesen gesammelt (nicht beim Umschalten)
	bool native = false, recomp = false, needsRebuild = false;
	QString updateVersion;   // update.json im Spielordner (scripts/vita-update.py check-all)
	QDateTime lastPlayed;
	qint64 playSeconds = 0;
};

class GameLibrary : public QAbstractListModel {
	Q_OBJECT
	Q_PROPERTY(int count READ count NOTIFY countChanged)
public:
	enum Role { IdRole = Qt::UserRole + 1, TitleRole, VersionRole, IconRole, BackgroundRole, ModeRole, NeedsRebuildRole,
	            LastPlayedRole, PlayTimeRole, UpdateRole, LastPlayedTsRole, PlaySecondsRole };
	explicit GameLibrary(const QString &root, QObject *parent = nullptr);
	int rowCount(const QModelIndex &parent = {}) const override;
	QVariant data(const QModelIndex &index, int role) const override;
	QHash<int, QByteArray> roleNames() const override;
	int count() const { return m_games.size(); }

	Q_INVOKABLE QVariantMap get(int row) const;               // alle Felder eines Spiels für QML
	Q_INVOKABLE QVariantMap byId(const QString &id) const;    // dasselbe über die Titel-ID ({} wenn unbekannt)
	// Ende des Protokolls des letzten Laufs (~/vita/home/last-game.log), wenn er zu diesem Spiel gehörte
	// (session.sh schreibt die ID nach last-game.id); sonst ""
	Q_INVOKABLE QString lastLog(const QString &id, int lines = 40) const;
	// Bilder eines Spiels für den Spiel-Hub (pic0, große LiveArea-Bilder), höchstens acht
	Q_INVOKABLE QVariantList media(const QString &id) const;
	Q_INVOKABLE void markStarted(const QString &id);          // zuletzt gespielt = jetzt
	Q_INVOKABLE void addPlayTime(const QString &id, int seconds);
	Q_INVOKABLE void rescan();
	// Spielstart über die Sitzung (home/session.sh): Anfrage schreiben, das Dashboard beendet sich danach selbst
	Q_INVOKABLE bool requestLaunch(const QString &id);
	// der letzte Lauf (von session.sh geschrieben): Titel, Exit-Code, Protokollauszug; leer, wenn er sauber endete
	Q_PROPERTY(QVariantMap lastRun READ lastRun NOTIFY lastRunChanged)
	QVariantMap lastRun() const { return m_lastRun; }
	Q_INVOKABLE void dismissLastRun();
	// Vorhang für den Übergang (phoenix-curtain): öffnen mit Icon und Titel, ob er schon steht, wegnehmen
	Q_INVOKABLE void startCurtain(const QUrl &icon, const QString &title, double phaseMs = 0);   // phaseMs: Start des Ladebalkens (Date.now())
	Q_INVOKABLE bool curtainReady() const;
	Q_INVOKABLE void dismissCurtain();
	// Kaltstart: Standbild liegt über dem ersten Bild, dann blendet das Dashboard es aus
	Q_INVOKABLE bool bootFadePending() const;
	Q_INVOKABLE bool bootCurtainReady() const;
	Q_INVOKABLE void dismissBootCurtain();
	Q_INVOKABLE void finishBootFade();
	Q_INVOKABLE QString bootImage() const;

signals:
	void countChanged();
	void lastRunChanged();

private:
	void load_meta();
	void take_session_results();   // Spielzeiten und Ergebnis des letzten Laufs aus session.sh übernehmen
	void save_meta() const;
	static QString describe_last(const QDateTime &t);
	static QString describe_time(qint64 s);
	QString m_root, m_meta;
	QVector<GameEntry> m_games;
	QFileSystemWatcher m_watch;
	QTimer m_debounce;
	QHash<QString, QPair<QDateTime, qint64>> m_saved;       // id -> (zuletzt gespielt, Spielzeit)
	QVariantMap m_lastRun;
	QString m_home;   // ~/vita/home: Anfrage (.launch), Spielzeiten (playtime.log), letzter Lauf (last-run)
};

// Sortierte/gefilterte Sicht auf die Bibliothek: Startseite (zuletzt gespielt vorne) und Bibliotheksraster.
class LibraryProxy : public QSortFilterProxyModel {
	Q_OBJECT
	// "recent" (zuletzt gespielt, nie gespielte nach Name dahinter), "name", "time" (Spielzeit)
	Q_PROPERTY(QString sortKey READ sortKey WRITE setSortKey NOTIFY sortKeyChanged)
	Q_PROPERTY(QString filter READ filter WRITE setFilter NOTIFY filterChanged)   // Teil des Titels oder der ID
	Q_PROPERTY(int count READ count NOTIFY countChanged)
public:
	explicit LibraryProxy(GameLibrary *src, const QString &sortKey, QObject *parent = nullptr);
	QString sortKey() const { return m_sort; }
	void setSortKey(const QString &k);
	QString filter() const { return m_filter; }
	void setFilter(const QString &f);
	int count() const { return rowCount(); }
	Q_INVOKABLE QVariantMap get(int row) const;
	Q_INVOKABLE int indexOf(const QString &id) const;   // Zeile eines Spiels, -1 wenn nicht sichtbar
signals:
	void sortKeyChanged();
	void filterChanged();
	void countChanged();
protected:
	bool lessThan(const QModelIndex &a, const QModelIndex &b) const override;
	bool filterAcceptsRow(int row, const QModelIndex &parent) const override;
private:
	GameLibrary *m_src;
	QString m_sort, m_filter;
};

// Kachelreihe der Startseite (PS5): vorne die Store-Kachel, dann die Spiele (zuletzt gespielt zuerst), hinten die
// Bibliothek-Kachel. Dieselben Rollen wie die Bibliothek, dazu "kind" ("store", "game", "library").
class HomeRowModel : public QAbstractListModel {
	Q_OBJECT
	Q_PROPERTY(int count READ count NOTIFY countChanged)
	Q_PROPERTY(int games READ games NOTIFY countChanged)
public:
	enum { KindRole = GameLibrary::PlaySecondsRole + 1 };
	explicit HomeRowModel(LibraryProxy *src, QObject *parent = nullptr);
	int rowCount(const QModelIndex &parent = {}) const override;
	QVariant data(const QModelIndex &index, int role) const override;
	QHash<int, QByteArray> roleNames() const override;
	int count() const { return rowCount(); }
	int games() const { return m_src->rowCount(); }
	Q_INVOKABLE QVariantMap get(int row) const;
	Q_INVOKABLE int indexOf(const QString &id) const;   // Zeile eines Spiels in der Reihe, -1 wenn unbekannt
signals:
	void countChanged();
private:
	LibraryProxy *m_src;
};
