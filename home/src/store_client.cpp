#include "store_client.h"
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>

static QUrl existingFile(const QString &path) {
	return QFileInfo::exists(path) ? QUrl::fromLocalFile(path) : QUrl();
}

static bool isDownload(const QString &op) { return op == QLatin1String("install") || op == QLatin1String("install-dlc"); }

StoreClient::StoreClient(const QString &gamesRoot, QObject *parent) : QAbstractListModel(parent), m_root(gamesRoot) {
	connect(&m_proc, &QProcess::readyReadStandardOutput, this, &StoreClient::onOut);
	connect(&m_proc, &QProcess::finished, this, &StoreClient::onFinished);
}

bool StoreClient::isInstalled(const QString &id) const {
	const QDir dir(m_root + "/" + id);
	return QFileInfo(dir.filePath("start-native.sh")).isExecutable() || QFileInfo(dir.filePath("start.sh")).isExecutable();
}

int StoreClient::rowCount(const QModelIndex &parent) const { return parent.isValid() ? 0 : m_entries.size(); }

QHash<int, QByteArray> StoreClient::roleNames() const {
	return {{IdRole, "gameId"}, {TitleRole, "title"}, {VersionRole, "version"}, {BytesRole, "bytes"},
	        {InstalledRole, "installed"}, {DlcsRole, "dlcs"}, {IconRole, "icon"}, {BackgroundRole, "background"},
	        {KeyartRole, "keyart"}, {AddedRole, "added"}};
}

QVariant StoreClient::data(const QModelIndex &index, int role) const {
	if (!index.isValid() || index.row() < 0 || index.row() >= m_entries.size()) return {};
	const StoreEntry &e = m_entries[index.row()];
	switch (role) {
	case IdRole: return e.id;
	case TitleRole: return e.title;
	case VersionRole: return e.version;
	case BytesRole: return static_cast<double>(e.bytes);
	case InstalledRole: return e.installed;
	case DlcsRole: return e.dlcs;
	case IconRole: return e.icon;
	case KeyartRole: return e.keyart;
	case BackgroundRole: return e.background;
	case AddedRole: return static_cast<double>(e.added);
	default: return {};
	}
}

QVariantMap StoreClient::get(int row) const {
	QVariantMap m;
	if (row < 0 || row >= m_entries.size()) return m;
	const StoreEntry &e = m_entries[row];
	m.insert("id", e.id);
	m.insert("title", e.title);
	m.insert("version", e.version);
	m.insert("bytes", static_cast<double>(e.bytes));
	m.insert("installed", e.installed);
	m.insert("dlcs", e.dlcs);
	m.insert("icon", e.icon);
	m.insert("keyart", e.keyart);
	m.insert("background", e.background);
	m.insert("added", static_cast<double>(e.added));
	m.insert("parental", e.parental);
	m.insert("region", e.region);
	m.insert("category", e.category);
	m.insert("contentId", e.contentId);
	m.insert("description", e.description);
	m.insert("genre", e.genre);
	m.insert("publisher", e.publisher);
	m.insert("year", e.year);
	return m;
}

QVariantMap StoreClient::byId(const QString &id) const {
	for (int i = 0; i < m_entries.size(); ++i)
		if (m_entries[i].id == id) return get(i);
	return {};
}

QString StoreClient::titleOf(const QString &id, const QString &dlc) const {
	for (const StoreEntry &e : m_entries) {
		if (e.id != id) continue;
		if (dlc.isEmpty()) return e.title.isEmpty() ? id : e.title;
		for (const QVariant &d : e.dlcs) {
			const QVariantMap m = d.toMap();
			if (m.value("id").toString() == dlc) return m.value("title").toString().isEmpty() ? dlc : m.value("title").toString();
		}
		return dlc;
	}
	return dlc.isEmpty() ? id : dlc;
}

void StoreClient::fillArt(StoreEntry &e) const {
	const QString suffix = QStringLiteral("/fs/app0/sce_sys/");
	const QString installed = m_root + "/" + e.id + suffix;
	const QString cached = QDir::homePath() + "/vita/store-art/" + e.id + suffix;
	auto pick = [&](const QString &rel) {
		const QUrl local = existingFile(installed + rel);
		return local.isEmpty() ? existingFile(cached + rel) : local;
	};
	e.icon = pick(QStringLiteral("icon0.png"));
	// pic0 ist das breite Motiv. Ohne pic0 bleibt keyart leer, das LiveArea-Bild ist nur Hintergrund.
	e.keyart = pick(QStringLiteral("pic0.png"));
	e.background = e.keyart;
	if (e.background.isEmpty()) e.background = pick(QStringLiteral("livearea/contents/bg0.png"));
	if (e.background.isEmpty()) e.background = pick(QStringLiteral("livearea/contents/bg.png"));
}

void StoreClient::touch() {
	++m_revision;
	emit revisionChanged();
}

void StoreClient::fillInstalled() {
	for (StoreEntry &e : m_entries) {
		e.installed = isInstalled(e.id);
		fillArt(e);
		for (int d = 0; d < e.dlcs.size(); ++d) {
			QVariantMap item = e.dlcs[d].toMap();
			item.insert("installed", QDir(m_root + "/" + e.id + "/fs/addcont0/" + item.value("id").toString()).exists());
			e.dlcs[d] = item;
		}
	}
}

void StoreClient::markInstalled() {
	fillInstalled();
	if (!m_entries.isEmpty()) emit dataChanged(index(0), index(m_entries.size() - 1));
	touch();
}

void StoreClient::applyCatalog(const QByteArray &json) {
	QVector<StoreEntry> next;
	const QJsonArray arr = QJsonDocument::fromJson(json).object().value("games").toArray();
	for (const QJsonValue &v : arr) {
		const QJsonObject o = v.toObject();
		StoreEntry e;
		e.id = o.value("id").toString();
		if (e.id.isEmpty() || e.id.contains(QLatin1Char('/')) || e.id.contains(QLatin1String(".."))) continue;
		e.title = o.value("title").toString();
		e.version = o.value("version").toString();
		e.bytes = o.value("bytes").toInteger();
		e.added = o.value("added").toInteger();
		e.parental = o.contains("parental") ? o.value("parental").toInt(-1) : -1;
		e.region = o.value("region").toString();
		e.category = o.value("category").toString();
		e.contentId = o.value("contentId").toString();
		e.description = o.value("description").toString();
		e.genre = o.value("genre").toString();
		e.publisher = o.value("publisher").toString();
		e.year = o.value("year").toVariant().toString();
		for (const QJsonValue &d : o.value("dlcs").toArray())
			e.dlcs.push_back(d.toObject().toVariantMap());
		next.push_back(e);
	}
	beginResetModel();
	m_entries = next;
	fillInstalled();
	endResetModel();
	emit countChanged();
	touch();
}

QVariantList StoreClient::queue() const {
	QVariantList out;
	for (const QStringList &j : m_jobs) {
		const QString id = j.value(1), dlc = j.value(2);
		out << QVariantMap{{"op", j.value(0)}, {"id", id}, {"dlc", dlc}, {"title", titleOf(id, dlc)}};
	}
	return out;
}

bool StoreClient::queued(const QString &id, const QString &dlc) const {
	for (const QStringList &j : m_jobs)
		if (j.value(1) == id && j.value(2) == dlc) return true;
	return false;
}

double StoreClient::eta() const {
	if (!m_busy || m_speed <= 1 || m_total <= 0) return -1;
	return double(m_total - m_done) / m_speed;
}

// Aufträge reihen sich ein (wie die Download-Warteschlange der PS5); der Katalog läuft danach
void StoreClient::enqueue(const QStringList &args) {
	if (args.size() < 2) return;
	if (m_busy && m_activeId == args.at(1) && m_activeDlc == args.value(2) && m_operation == args.at(0)) return;
	for (const QStringList &j : m_jobs)
		if (j == args) return;
	m_jobs << args;
	if (m_proc.state() == QProcess::NotRunning) next();
	else emit stateChanged();
}

void StoreClient::next() {
	if (m_proc.state() != QProcess::NotRunning) return;
	if (!m_jobs.isEmpty()) { start(m_jobs.takeFirst()); return; }
	if (m_catalogPending) { m_catalogPending = false; start({"catalog"}); }
}

void StoreClient::start(const QStringList &args) {
	const QString script = QDir::homePath() + "/vita/store-client.py";
	if (!QFileInfo::exists(script)) {
		m_error = "Store-Client fehlt auf dem Tablet";
		m_jobs.clear();
		emit stateChanged();
		return;
	}
	m_error.clear();
	m_label.clear();
	m_buf.clear();
	m_cancel = false;
	m_operation = args.value(0);
	m_catalog = m_operation == QLatin1String("catalog");
	m_activeId = m_catalog ? QString() : args.value(1);
	m_activeDlc = m_catalog ? QString() : args.value(2);
	// Der Katalog darf Spielen nicht sperren. busy gilt nur für Laden und Löschen.
	m_busy = !m_catalog;
	if (!m_catalog) { m_progress = 0; m_done = 0; m_total = 0; m_lastBytes = -1; m_speed = 0; m_clock.restart(); }
	emit stateChanged();
	m_proc.start("python3", QStringList{script} + args);
}

void StoreClient::cancel() {
	if (m_catalog || m_proc.state() == QProcess::NotRunning) return;
	if (!isDownload(m_operation)) return;
	m_cancel = true;
	m_proc.kill();
}

void StoreClient::dequeue(const QString &id, const QString &dlc) {
	for (int i = 0; i < m_jobs.size(); ++i)
		if (m_jobs[i].value(1) == id && m_jobs[i].value(2) == dlc) { m_jobs.removeAt(i); emit stateChanged(); return; }
}

void StoreClient::refresh() {
	if (m_proc.state() != QProcess::NotRunning) { m_catalogPending = true; return; }
	start({"catalog"});
}
void StoreClient::install(const QString &id) { enqueue({"install", id}); }
void StoreClient::remove(const QString &id) { enqueue({"remove", id}); }
void StoreClient::installDlc(const QString &id, const QString &dlc) { enqueue({"install-dlc", id, dlc}); }
void StoreClient::removeDlc(const QString &id, const QString &dlc) { enqueue({"remove-dlc", id, dlc}); }

void StoreClient::onOut() {
	m_buf += m_proc.readAllStandardOutput();
	bool changed = false;
	while (true) {
		const int nl = m_buf.indexOf('\n');
		if (nl < 0) break;
		const QByteArray line = m_buf.left(nl).trimmed();
		m_buf = m_buf.mid(nl + 1);
		if (m_catalog && line.startsWith('{')) {
			applyCatalog(line);
			continue;
		}
		const QString text = QString::fromUtf8(line);
		if (m_catalog && text.startsWith(QLatin1String("art "))) {
			const QString id = text.mid(4).trimmed();
			for (int i = 0; i < m_entries.size(); ++i) {
				if (m_entries[i].id != id) continue;
				const QUrl icon = m_entries[i].icon;
				const QUrl keyart = m_entries[i].keyart;
				const QUrl background = m_entries[i].background;
				fillArt(m_entries[i]);
				if (m_entries[i].icon == icon && m_entries[i].keyart == keyart && m_entries[i].background == background) break;
				emit dataChanged(index(i), index(i), {IconRole, KeyartRole, BackgroundRole});
				touch();
				break;
			}
			continue;
		}
		if (text.startsWith(QLatin1String("progress "))) { m_progress = text.mid(9).toDouble(); changed = true; }
		else if (text.startsWith(QLatin1String("status "))) { m_label = text.mid(7); changed = true; }
		else if (text.startsWith(QLatin1String("bytes "))) {
			const QStringList f = text.split(' ');
			if (f.size() == 3) {
				m_done = f[1].toLongLong();
				m_total = f[2].toLongLong();
				const qint64 now = m_clock.elapsed();
				if (m_lastBytes >= 0 && now > m_lastMs) {
					const double inst = double(m_done - m_lastBytes) * 1000.0 / double(now - m_lastMs);
					// Bereits vorhandene Dateien springen sofort weiter: solche Sprünge zählen nicht als Tempo
					if (inst >= 0 && inst < 500.0 * 1024 * 1024)
						m_speed = m_speed <= 0 ? inst : 0.85 * m_speed + 0.15 * inst;
				}
				m_lastBytes = m_done;
				m_lastMs = now;
				changed = true;
			}
		}
	}
	if (changed) emit stateChanged();
}

void StoreClient::onFinished(int code, QProcess::ExitStatus) {
	const QString id = m_activeId, dlc = m_activeDlc, op = m_operation;
	const bool wasCatalog = m_catalog;
	m_busy = false;
	m_activeId.clear();
	m_activeDlc.clear();
	m_operation.clear();
	m_label.clear();
	m_speed = 0;
	if (m_cancel) {
		m_cancel = false;
		m_progress = 0;
		emit stateChanged();
		next();
		return;
	}
	const QString err = QString::fromUtf8(m_proc.readAllStandardError()).trimmed();
	if (code != 0) {
		m_error = err.isEmpty() ? QString("Store-Fehler %1").arg(code) : err.section('\n', -1);
		if (!wasCatalog) emit finished(id, dlc, op, false, titleOf(id, dlc), m_error);
	} else {
		m_error.clear();
		m_progress = 1;
		markInstalled();
		if (!wasCatalog) {
			emit libraryChanged();
			emit finished(id, dlc, op, true, titleOf(id, dlc), QString());
		}
	}
	emit stateChanged();
	next();
}
