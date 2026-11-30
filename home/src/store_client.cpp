#include "store_client.h"
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>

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
	        {InstalledRole, "installed"}, {DlcsRole, "dlcs"}};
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
	return m;
}

void StoreClient::fillInstalled() {
	for (StoreEntry &e : m_entries) {
		e.installed = isInstalled(e.id);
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
}

void StoreClient::applyCatalog(const QByteArray &json) {
	QVector<StoreEntry> next;
	const QJsonArray arr = QJsonDocument::fromJson(json).object().value("games").toArray();
	for (const QJsonValue &v : arr) {
		const QJsonObject o = v.toObject();
		StoreEntry e;
		e.id = o.value("id").toString();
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
}

void StoreClient::start(const QStringList &args) {
	if (m_busy) return;
	const QString script = QDir::homePath() + "/vita/store-client.py";
	if (!QFileInfo::exists(script)) {
		m_error = "Store-Client fehlt auf dem Tablet";
		emit stateChanged();
		return;
	}
	m_busy = true;
	m_error.clear();
	m_label.clear();
	m_buf.clear();
	m_catalog = args.value(0) == "catalog";
	if (!m_catalog) m_progress = 0;
	emit stateChanged();
	m_proc.start("python3", QStringList{script} + args);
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
		if (text.startsWith("progress ")) m_progress = text.mid(9).toDouble();
		else if (text.startsWith("status ")) m_label = text.mid(7);
		emit stateChanged();
	}
}

void StoreClient::onFinished(int code, QProcess::ExitStatus) {
	const QString err = QString::fromUtf8(m_proc.readAllStandardError()).trimmed();
	m_busy = false;
	if (code != 0) m_error = err.isEmpty() ? QString("Store-Fehler %1").arg(code) : err;
	else {
		m_error.clear();
		m_label.clear();
		m_progress = 1;
		markInstalled();
		if (!m_catalog) emit libraryChanged();
	}
	emit stateChanged();
}
