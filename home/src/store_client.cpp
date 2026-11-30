#include "store_client.h"
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>

static QUrl existingFile(const QString &path) {
	return QFileInfo::exists(path) ? QUrl::fromLocalFile(path) : QUrl();
}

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
	        {KeyartRole, "keyart"}};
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
	m.insert("bytes", e.bytes);
	m.insert("installed", e.installed);
	m.insert("dlcs", e.dlcs);
	m.insert("icon", e.icon);
	m.insert("keyart", e.keyart);
	m.insert("background", e.background);
	return m;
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

void StoreClient::start(const QStringList &args) {
	if (m_proc.state() != QProcess::NotRunning) {
		// Ein laufender Katalog darf Laden oder Löschen nicht verschlucken.
		if (m_catalog && !args.isEmpty() && args.at(0) != QLatin1String("catalog"))
			m_queued = args;
		return;
	}
	const QString script = QDir::homePath() + "/vita/store-client.py";
	if (!QFileInfo::exists(script)) {
		m_error = "Store-Client fehlt auf dem Tablet";
		emit stateChanged();
		return;
	}
	m_error.clear();
	m_label.clear();
	m_buf.clear();
	m_cancel = false;
	m_operation = args.value(0);
	m_catalog = m_operation == QLatin1String("catalog");
	m_activeId = (!m_catalog && args.size() >= 2) ? args.at(1) : QString();
	// Der Katalog darf Spielen nicht sperren. busy gilt nur für Laden und Löschen.
	m_busy = !m_catalog;
	if (!m_catalog) m_progress = 0;
	emit stateChanged();
	m_proc.start("python3", QStringList{script} + args);
}

void StoreClient::cancel() {
	m_queued.clear();
	if (m_catalog || m_proc.state() == QProcess::NotRunning) return;
	if (m_operation != QLatin1String("install") && m_operation != QLatin1String("install-dlc")) return;
	m_cancel = true;
	m_proc.kill();
}

void StoreClient::refresh() { start({"catalog"}); }
void StoreClient::install(const QString &id) { start({"install", id}); }
void StoreClient::remove(const QString &id) { start({"remove", id}); }
void StoreClient::installDlc(const QString &id, const QString &dlc) { start({"install-dlc", id, dlc}); }
void StoreClient::removeDlc(const QString &id, const QString &dlc) { start({"remove-dlc", id, dlc}); }

void StoreClient::onOut() {
	m_buf += m_proc.readAllStandardOutput();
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
		if (text.startsWith("progress ")) m_progress = text.mid(9).toDouble();
		else if (text.startsWith("status ")) m_label = text.mid(7);
		emit stateChanged();
	}
}

void StoreClient::onFinished(int code, QProcess::ExitStatus) {
	if (m_cancel) {
		m_cancel = false;
		m_busy = false;
		m_activeId.clear();
		m_operation.clear();
		m_label.clear();
		m_progress = 0;
		emit stateChanged();
		return;
	}
	const QString err = QString::fromUtf8(m_proc.readAllStandardError()).trimmed();
	m_busy = false;
	m_activeId.clear();
	m_operation.clear();
	if (code != 0) m_error = err.isEmpty() ? QString("Store-Fehler %1").arg(code) : err;
	else {
		m_error.clear();
		m_label.clear();
		m_progress = 1;
		markInstalled();
		if (!m_catalog) emit libraryChanged();
	}
	emit stateChanged();
	if (!m_queued.isEmpty()) {
		const QStringList next = m_queued;
		m_queued.clear();
		start(next);
	}
}
