#include "game_library.h"
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QCoreApplication>
#include <QProcess>
#include <algorithm>

// param.sfo: Kopf "\0PSF", Schlüssel- und Datentabelle; gelesen werden TITLE und APP_VER
static QHash<QString, QString> read_sfo(const QString &path) {
	QHash<QString, QString> out;
	QFile f(path);
	if (!f.open(QIODevice::ReadOnly)) return out;
	const QByteArray d = f.readAll();
	if (d.size() < 20 || d.left(4) != QByteArray("\0PSF", 4)) return out;
	auto u32 = [&](int o) { return o + 4 <= d.size() ? *reinterpret_cast<const quint32 *>(d.constData() + o) : 0u; };
	auto u16 = [&](int o) { return o + 2 <= d.size() ? *reinterpret_cast<const quint16 *>(d.constData() + o) : quint16(0); };
	const quint32 ko = u32(8), dof = u32(12), n = u32(16);
	for (quint32 i = 0; i < n && 20 + 16 * (i + 1) <= quint32(d.size()); i++) {
		const int e = 20 + 16 * int(i);
		const int key = int(ko + u16(e)), len = int(u32(e + 4)), dat = int(dof + u32(e + 12));
		if (key >= d.size() || dat + len > d.size()) continue;
		const QString k = QString::fromLatin1(d.constData() + key);
		out.insert(k, QString::fromUtf8(d.constData() + dat, len).remove(QChar('\0')).trimmed());
	}
	return out;
}

GameLibrary::GameLibrary(const QString &root, QObject *parent) : QAbstractListModel(parent), m_root(root) {
	m_meta = QDir(root).absoluteFilePath("../library.json");
	m_home = QDir(root).absoluteFilePath("../home");
	m_debounce.setSingleShot(true);
	m_debounce.setInterval(800);   // (ein Spiel kommt in vielen Dateien an: erst nach einer kurzen Ruhe neu einlesen)
	connect(&m_debounce, &QTimer::timeout, this, &GameLibrary::rescan);
	connect(&m_watch, &QFileSystemWatcher::directoryChanged, this, [this] { m_debounce.start(); });
	if (QDir(root).exists()) m_watch.addPath(root);
	load_meta();
	take_session_results();
	rescan();
}

// session.sh hängt nach jedem Spiel "<id> <sekunden>" an playtime.log und schreibt last-run (id, Exit-Code, Protokoll)
void GameLibrary::take_session_results() {
	QFile pl(m_home + "/playtime.log");
	if (pl.open(QIODevice::ReadOnly)) {
		for (const QByteArray &line : pl.readAll().split('\n')) {
			const QList<QByteArray> f = line.trimmed().split(' ');
			if (f.size() == 2) m_saved[QString::fromUtf8(f[0])].second += f[1].toLongLong();
		}
		pl.close(); pl.remove();
		save_meta();
	}
	QFile lr(m_home + "/last-run");
	if (lr.open(QIODevice::ReadOnly)) {
		const QList<QByteArray> lines = lr.readAll().split('\n');
		lr.close(); lr.remove();
		if (lines.size() >= 2) {
			const QString id = QString::fromUtf8(lines[0]).trimmed();
			const int rc = lines[1].trimmed().toInt();
			// 0: normal beendet; 130/143/137: über den Touch-Wächter beendet (Nativ endet auf SIGTERM mit 130) -- kein Fehler
			if (rc != 0 && rc != 130 && rc != 143 && rc != 137) {
				QStringList log; for (int i = 2; i < lines.size(); i++) if (!lines[i].trimmed().isEmpty()) log << QString::fromUtf8(lines[i]);
				m_lastRun = { { "gameId", id }, { "code", rc }, { "log", log.mid(qMax(0, log.size() - 8)).join('\n') } };
				emit lastRunChanged();
			}
		}
	}
}

// pic0 und die großen LiveArea-Bilder. Einmal beim Einlesen, damit der Wechsel im Menü nicht das Verzeichnis abläuft.
static QVariantList collect_media(const QString &sys) {
	QVariantList out;
	QStringList files;
	if (QFileInfo::exists(sys + "/pic0.png")) files << sys + "/pic0.png";
	const QDir live(sys + "/livearea/contents");
	for (const QFileInfo &fi : live.entryInfoList({ "*.png", "*.PNG" }, QDir::Files, QDir::Name))
		if (fi.size() > 40 * 1024) files << fi.absoluteFilePath();   // (kleine Rahmen und Knöpfe auslassen)
	for (const QString &f : files.mid(0, 8)) out << QUrl::fromLocalFile(f);
	return out;
}

QVariantList GameLibrary::media(const QString &id) const {
	for (const GameEntry &g : m_games)
		if (g.id == id) return g.media;
	return {};
}

void GameLibrary::dismissLastRun() { m_lastRun.clear(); emit lastRunChanged(); }

bool GameLibrary::requestLaunch(const QString &id) {
	QDir().mkpath(m_home);
	QFile f(m_home + "/.launch");
	if (!f.open(QIODevice::WriteOnly)) return false;
	f.write(id.toUtf8() + "\n");
	markStarted(id);
	return true;
}

void GameLibrary::load_meta() {
	QFile f(m_meta);
	if (!f.open(QIODevice::ReadOnly)) return;
	const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
	for (auto it = o.begin(); it != o.end(); ++it) {
		const QJsonObject g = it.value().toObject();
		m_saved.insert(it.key(), { QDateTime::fromString(g.value("lastPlayed").toString(), Qt::ISODate),
		                           qint64(g.value("playSeconds").toDouble()) });
	}
}

void GameLibrary::save_meta() const {
	QJsonObject o;
	for (auto it = m_saved.begin(); it != m_saved.end(); ++it) {
		QJsonObject g;
		if (it->first.isValid()) g.insert("lastPlayed", it->first.toString(Qt::ISODate));
		g.insert("playSeconds", double(it->second));
		o.insert(it.key(), g);
	}
	QFile f(m_meta + ".tmp");
	if (f.open(QIODevice::WriteOnly)) { f.write(QJsonDocument(o).toJson()); f.close(); QFile::remove(m_meta); f.rename(m_meta); }
}

void GameLibrary::rescan() {
	QVector<GameEntry> games;
	const QDir root(m_root);
	for (const QString &id : root.entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
		GameEntry g;
		g.id = id;
		g.dir = root.absoluteFilePath(id);
		const QDir dir(g.dir);
		g.native = QFileInfo(dir.filePath("start-native.sh")).isExecutable();
		g.recomp = QFileInfo(dir.filePath("start.sh")).isExecutable();
		if (!g.native && !g.recomp) continue;   // (noch kein startbares Spiel: z. B. halb kopiert)
		const QString sys = dir.filePath("fs/app0/sce_sys");
		const auto sfo = read_sfo(sys + "/param.sfo");
		g.title = sfo.value("TITLE", sfo.value("STITLE", id));
		QString v = sfo.value("APP_VER");
		while (v.startsWith('0') && v.size() > 1 && v[1] != '.') v.remove(0, 1);
		g.version = v;
		g.needsRebuild = QFileInfo(dir.filePath("missed_functions.txt")).size() > 0;
		{ QFile u(dir.filePath("update.json")); if (u.open(QIODevice::ReadOnly)) g.updateVersion = QJsonDocument::fromJson(u.readAll()).object().value("version").toString(); }
		if (QFileInfo::exists(sys + "/icon0.png")) g.icon = QUrl::fromLocalFile(sys + "/icon0.png");
		// Hintergrund: pic0.png, sonst das LiveArea-Bild, sonst (leer) das vergrößerte Icon in QML
		for (const QString &c : { sys + "/pic0.png", sys + "/livearea/contents/bg0.png", sys + "/livearea/contents/bg.png" })
			if (QFileInfo::exists(c)) { g.background = QUrl::fromLocalFile(c); break; }
		g.media = collect_media(sys);
		const auto saved = m_saved.value(id);
		g.lastPlayed = saved.first;
		g.playSeconds = saved.second;
		games.push_back(g);
	}
	// zuletzt gespielt zuerst, nie gespielte alphabetisch dahinter (wie die PS5)
	std::stable_sort(games.begin(), games.end(), [](const GameEntry &a, const GameEntry &b) {
		if (a.lastPlayed.isValid() != b.lastPlayed.isValid()) return a.lastPlayed.isValid();
		if (a.lastPlayed.isValid()) return a.lastPlayed > b.lastPlayed;
		return a.title.compare(b.title, Qt::CaseInsensitive) < 0;
	});
	beginResetModel();
	const bool changed = games.size() != m_games.size();
	m_games = games;
	endResetModel();
	if (changed) emit countChanged();
}

int GameLibrary::rowCount(const QModelIndex &parent) const { return parent.isValid() ? 0 : m_games.size(); }

QString GameLibrary::describe_last(const QDateTime &t) {
	if (!t.isValid()) return QStringLiteral("noch nicht gespielt");
	const qint64 days = t.date().daysTo(QDate::currentDate());
	if (days <= 0) return QStringLiteral("heute");
	if (days == 1) return QStringLiteral("gestern");
	if (days < 7) return QStringLiteral("vor %1 Tagen").arg(days);
	return t.date().toString("dd.MM.yyyy");
}

QString GameLibrary::describe_time(qint64 s) {
	if (s < 60) return {};
	if (s < 3600) return QStringLiteral("%1 Min.").arg(s / 60);
	return QStringLiteral("%1 Std. %2 Min.").arg(s / 3600).arg((s % 3600) / 60);
}

QVariant GameLibrary::data(const QModelIndex &index, int role) const {
	if (!index.isValid() || index.row() >= m_games.size()) return {};
	const GameEntry &g = m_games[index.row()];
	switch (role) {
	case IdRole: return g.id;
	case TitleRole: return g.title;
	case VersionRole: return g.version;
	case IconRole: return g.icon;
	case BackgroundRole: return g.background;
	case ModeRole: return g.native ? QStringLiteral("Direkt") : QStringLiteral("Rekompiliert");
	case NeedsRebuildRole: return g.needsRebuild;
	case LastPlayedRole: return describe_last(g.lastPlayed);
	case PlayTimeRole: return describe_time(g.playSeconds);
	case UpdateRole: return g.updateVersion;
	case LastPlayedTsRole: return g.lastPlayed.isValid() ? double(g.lastPlayed.toSecsSinceEpoch()) : 0.0;
	case PlaySecondsRole: return double(g.playSeconds);
	}
	return {};
}

QHash<int, QByteArray> GameLibrary::roleNames() const {
	return { { IdRole, "gameId" }, { TitleRole, "title" }, { VersionRole, "version" }, { IconRole, "icon" },
	         { BackgroundRole, "background" }, { ModeRole, "mode" }, { NeedsRebuildRole, "needsRebuild" },
	         { LastPlayedRole, "lastPlayed" }, { PlayTimeRole, "playTime" }, { UpdateRole, "update" },
	         { LastPlayedTsRole, "lastPlayedTs" }, { PlaySecondsRole, "playSeconds" } };
}

QVariantMap GameLibrary::get(int row) const {
	QVariantMap m;
	if (row < 0 || row >= m_games.size()) return m;
	const auto roles = roleNames();
	for (auto it = roles.begin(); it != roles.end(); ++it) m.insert(QString::fromUtf8(it.value()), data(index(row), it.key()));
	return m;
}

void GameLibrary::markStarted(const QString &id) {
	auto &s = m_saved[id];
	s.first = QDateTime::currentDateTime();
	save_meta();
}

void GameLibrary::addPlayTime(const QString &id, int seconds) {
	m_saved[id].second += seconds;
	save_meta();
}

QVariantMap GameLibrary::byId(const QString &id) const {
	for (int i = 0; i < m_games.size(); i++)
		if (m_games[i].id == id) return get(i);
	return {};
}

QString GameLibrary::lastLog(const QString &id, int lines) const {
	QFile idf(m_home + "/last-game.id");
	if (!idf.open(QIODevice::ReadOnly) || QString::fromUtf8(idf.readLine()).trimmed() != id) return {};
	QFile f(m_home + "/last-game.log");
	if (!f.open(QIODevice::ReadOnly)) return {};
	if (f.size() > 64 * 1024) f.seek(f.size() - 64 * 1024);   // (nur das Ende lesen: Protokolle werden groß)
	QStringList all = QString::fromUtf8(f.readAll()).split('\n');
	while (!all.isEmpty() && all.last().trimmed().isEmpty()) all.removeLast();
	return all.mid(qMax(0, int(all.size()) - lines)).join('\n');
}

LibraryProxy::LibraryProxy(GameLibrary *src, const QString &sortKey, QObject *parent)
	: QSortFilterProxyModel(parent), m_src(src), m_sort(sortKey) {
	setSourceModel(src);
	setDynamicSortFilter(true);
	sort(0);
	connect(this, &QAbstractItemModel::rowsInserted, this, &LibraryProxy::countChanged);
	connect(this, &QAbstractItemModel::rowsRemoved, this, &LibraryProxy::countChanged);
	connect(this, &QAbstractItemModel::modelReset, this, &LibraryProxy::countChanged);
	connect(this, &QAbstractItemModel::layoutChanged, this, &LibraryProxy::countChanged);
}

void LibraryProxy::setSortKey(const QString &k) {
	if (k == m_sort) return;
	m_sort = k;
	invalidate();
	sort(0);
	emit sortKeyChanged();
}

void LibraryProxy::setFilter(const QString &f) {
	if (f == m_filter) return;
	m_filter = f;
	invalidateFilter();
	emit filterChanged();
	emit countChanged();
}

bool LibraryProxy::lessThan(const QModelIndex &a, const QModelIndex &b) const {
	const QString ta = a.data(GameLibrary::TitleRole).toString(), tb = b.data(GameLibrary::TitleRole).toString();
	const int byName = QString::localeAwareCompare(ta, tb);
	if (m_sort == "time") {
		const double sa = a.data(GameLibrary::PlaySecondsRole).toDouble(), sb = b.data(GameLibrary::PlaySecondsRole).toDouble();
		if (sa != sb) return sa > sb;
	} else if (m_sort == "recent") {
		const double la = a.data(GameLibrary::LastPlayedTsRole).toDouble(), lb = b.data(GameLibrary::LastPlayedTsRole).toDouble();
		if (la != lb) return la > lb;
	}
	return byName < 0;
}

bool LibraryProxy::filterAcceptsRow(int row, const QModelIndex &parent) const {
	if (m_filter.isEmpty()) return true;
	const QModelIndex i = m_src->index(row, 0, parent);
	return i.data(GameLibrary::TitleRole).toString().contains(m_filter, Qt::CaseInsensitive)
	    || i.data(GameLibrary::IdRole).toString().contains(m_filter, Qt::CaseInsensitive);
}

QVariantMap LibraryProxy::get(int row) const {
	if (row < 0 || row >= rowCount()) return {};
	return m_src->get(mapToSource(index(row, 0)).row());
}

int LibraryProxy::indexOf(const QString &id) const {
	for (int r = 0; r < rowCount(); r++)
		if (index(r, 0).data(GameLibrary::IdRole).toString() == id) return r;
	return -1;
}

// ---- Vorhang (phoenix-curtain, liegt neben dem Dashboard) ----
static const char CURTAIN_READY[] = "/tmp/phoenix-curtain.ready", CURTAIN_STOP[] = "/tmp/phoenix-curtain.stop";

void GameLibrary::startCurtain(const QUrl &icon, const QString &title, double phaseMs) {
	// "Halten" im Fenstermanager (phoenix-wm): das Spielfenster entsteht unter dem Vorhang, der Vorhang nimmt es beim Gehen weg
	const QString wm = QCoreApplication::applicationDirPath() + "/phoenix-wm";
	if (QFile::exists(wm)) QProcess::execute(wm, {"--hold", "1"});
	QFile::remove(CURTAIN_READY);
	QStringList args { "--ready-file", CURTAIN_READY, "--stop-file", CURTAIN_STOP, "--game-title", title };
	if (icon.isLocalFile()) args << "--game-icon" << icon.toLocalFile();
	if (phaseMs > 0) args << "--phase-ms" << QString::number(qint64(phaseMs));   // (das Lauflicht des Ladebalkens läuft nahtlos weiter)
	QProcess::startDetached(QCoreApplication::applicationDirPath() + "/phoenix-curtain", args);
}

bool GameLibrary::curtainReady() const { return QFileInfo::exists(CURTAIN_READY); }

void GameLibrary::dismissCurtain() {
	QFile f(CURTAIN_STOP);
	if (f.open(QIODevice::WriteOnly)) f.write("1");
}

static const char BOOT_FADE[] = "/tmp/phoenix-boot.fade", BOOT_READY[] = "/tmp/phoenix-boot.ready";
static const char BOOT_STOP[] = "/tmp/phoenix-boot.stop", BOOT_DONE[] = "/tmp/phoenix-booted";

bool GameLibrary::bootFadePending() const { return QFileInfo::exists(BOOT_FADE); }
bool GameLibrary::bootCurtainReady() const { return QFileInfo::exists(BOOT_READY); }
QString GameLibrary::bootImage() const { return QUrl::fromLocalFile(m_home + "/phoenix-boot.png").toString(); }
void GameLibrary::dismissBootCurtain() {
	QFile f(BOOT_STOP);
	if (f.open(QIODevice::WriteOnly)) f.write("1");
}
void GameLibrary::finishBootFade() {
	QFile::remove(BOOT_FADE);
	QFile f(BOOT_DONE);
	if (f.open(QIODevice::WriteOnly)) f.write("1");
}

// ---- Kachelreihe der Startseite ----
HomeRowModel::HomeRowModel(LibraryProxy *src, QObject *parent) : QAbstractListModel(parent), m_src(src) {
	auto reset = [this] { beginResetModel(); endResetModel(); emit countChanged(); };
	connect(src, &QAbstractItemModel::modelReset, this, reset);
	connect(src, &QAbstractItemModel::rowsInserted, this, reset);
	connect(src, &QAbstractItemModel::rowsRemoved, this, reset);
	connect(src, &QAbstractItemModel::layoutChanged, this, reset);
	connect(src, &QAbstractItemModel::dataChanged, this, [this](const QModelIndex &a, const QModelIndex &b, const QList<int> &roles) {
		emit dataChanged(index(a.row() + 1), index(b.row() + 1), roles);
	});
}

int HomeRowModel::rowCount(const QModelIndex &parent) const { return parent.isValid() ? 0 : m_src->rowCount() + 2; }

QVariant HomeRowModel::data(const QModelIndex &index, int role) const {
	const int r = index.row(), n = m_src->rowCount();
	if (r < 0 || r > n + 1) return {};
	if (r == 0 || r == n + 1) {
		const bool store = r == 0;
		switch (role) {
		case KindRole: return store ? QStringLiteral("store") : QStringLiteral("library");
		case GameLibrary::TitleRole: return store ? QStringLiteral("Store") : QStringLiteral("Spielbibliothek");
		case GameLibrary::IdRole: return QString();
		default: return {};
		}
	}
	if (role == KindRole) return QStringLiteral("game");
	return m_src->index(r - 1, 0).data(role);
}

QHash<int, QByteArray> HomeRowModel::roleNames() const {
	QHash<int, QByteArray> r = m_src->roleNames();
	r.insert(KindRole, "kind");
	return r;
}

QVariantMap HomeRowModel::get(int row) const {
	QVariantMap m;
	if (row < 0 || row >= rowCount()) return m;
	const auto roles = roleNames();
	for (auto it = roles.begin(); it != roles.end(); ++it) m.insert(QString::fromUtf8(it.value()), data(index(row), it.key()));
	return m;
}

int HomeRowModel::indexOf(const QString &id) const {
	const int r = m_src->indexOf(id);
	return r < 0 ? -1 : r + 1;
}
