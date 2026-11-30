#include "save_manager.h"
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QtConcurrent>

// rekursiv kopieren (Ordner, Dateien; Rechte bleiben die Voreinstellung -- Spielstände brauchen keine besonderen)
static bool copy_tree(const QString &from, const QString &to) {
	if (!QDir().mkpath(to)) return false;
	QDirIterator it(from, QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System, QDirIterator::Subdirectories);
	const QDir src(from);
	while (it.hasNext()) {
		const QString p = it.next();
		const QFileInfo fi = it.fileInfo();
		const QString dst = to + "/" + src.relativeFilePath(p);
		if (fi.isDir() && !fi.isSymLink()) { if (!QDir().mkpath(dst)) return false; }
		else { QFile::remove(dst); if (!QFile::copy(p, dst)) return false; }
	}
	return true;
}

static qint64 tree_size(const QString &dir) {
	qint64 n = 0;
	QDirIterator it(dir, QDir::Files | QDir::Hidden | QDir::System, QDirIterator::Subdirectories);
	while (it.hasNext()) { it.next(); n += it.fileInfo().size(); }
	return n;
}

static QString human(qint64 b) {
	if (b < 1024 * 1024) return QStringLiteral("%1 KB").arg(qMax<qint64>(1, b / 1024));
	return QStringLiteral("%1 MB").arg(double(b) / (1024 * 1024), 0, 'f', 1);
}

SaveManager::SaveManager(const QString &gamesRoot, QObject *parent) : QObject(parent), m_games(gamesRoot) {}

QString SaveManager::saveDir(const QString &id) const { return QDir::cleanPath(QDir(m_games).absoluteFilePath(id + "/fs/savedata0")); }
QString SaveManager::backupRoot(const QString &id) const { return QDir::cleanPath(QDir(m_games).absoluteFilePath("../saves/" + id)); }

void SaveManager::setMessage(const QString &m) {
	if (m == m_message) return;
	m_message = m;
	emit messageChanged();
}

QVariantList SaveManager::list(const QString &id) const {
	QVariantList out;
	if (id.isEmpty()) return out;
	const QFileInfo cur(saveDir(id));
	if (cur.isDir()) {
		const qint64 b = tree_size(cur.filePath());
		out << QVariantMap { { "path", cur.filePath() }, { "title", QStringLiteral("Aktueller Spielstand") },
		                     { "detail", cur.lastModified().toString("dd.MM.yyyy  HH:mm") + "   ·   " + human(b) },
		                     { "kind", "current" }, { "bytes", b } };
	}
	QVariantList entries;   // Sicherungen und ältere Kopien, nach Datum sortiert
	const QDir br(backupRoot(id));
	for (const QFileInfo &fi : br.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name | QDir::Reversed)) {
		const QDateTime t = QDateTime::fromString(fi.fileName().left(19), "yyyy-MM-dd_HH-mm-ss");
		QString label;
		{ QFile l(fi.filePath() + "/.label"); if (l.open(QIODevice::ReadOnly)) label = QString::fromUtf8(l.readAll()).trimmed(); }
		const qint64 b = tree_size(fi.filePath());
		entries << QVariantMap { { "path", fi.filePath() },
		                         { "title", (t.isValid() ? t.toString("dd.MM.yyyy  HH:mm") : fi.fileName()) + (label.isEmpty() ? "" : "   ·   " + label) },
		                         { "detail", QStringLiteral("Sicherung   ·   ") + human(b) }, { "kind", "backup" }, { "bytes", b },
		                         { "ts", double(t.isValid() ? t.toSecsSinceEpoch() : fi.lastModified().toSecsSinceEpoch()) } };
	}
	const QDir fs(QDir::cleanPath(QDir(m_games).absoluteFilePath(id + "/fs")));
	for (const QFileInfo &fi : fs.entryInfoList({ "savedata0.*" }, QDir::Dirs | QDir::NoDotAndDotDot)) {
		const qint64 b = tree_size(fi.filePath());
		entries << QVariantMap { { "path", fi.filePath() }, { "title", fi.fileName().mid(10) },
		                         { "detail", QStringLiteral("ältere Kopie im Spielordner   ·   ") + fi.lastModified().toString("dd.MM.yyyy") + "   ·   " + human(b) },
		                         { "kind", "copy" }, { "bytes", b }, { "ts", double(fi.lastModified().toSecsSinceEpoch()) } };
	}
	std::sort(entries.begin(), entries.end(), [](const QVariant &a, const QVariant &b) {
		return a.toMap().value("ts").toDouble() > b.toMap().value("ts").toDouble();
	});
	out << entries;
	return out;
}

void SaveManager::run(const QString &id, const QString &startMsg, std::function<QString()> job) {
	if (m_busy) return;
	m_busy = true;
	emit busyChanged();
	setMessage(startMsg);
	auto *w = new QFutureWatcher<QString>(this);
	connect(w, &QFutureWatcher<QString>::finished, this, [this, w, id] {
		setMessage(w->result());
		m_busy = false;
		emit busyChanged();
		emit listChanged(id);
		w->deleteLater();
	});
	w->setFuture(QtConcurrent::run(job));
}

// (läuft im Hintergrund-Thread: nur Dateisystem, keine QObject-Zugriffe)
static QString do_backup(const QString &from, const QString &root, const QString &label) {
	if (!QFileInfo(from).isDir()) return QStringLiteral("Kein Spielstand vorhanden.");
	const QString dst = root + "/" + QDateTime::currentDateTime().toString("yyyy-MM-dd_HH-mm-ss");
	if (QFileInfo::exists(dst)) return QStringLiteral("Bitte eine Sekunde warten.");
	if (!copy_tree(from, dst + ".tmp")) { QDir(dst + ".tmp").removeRecursively(); return QStringLiteral("Sichern fehlgeschlagen (Speicher voll?)."); }
	if (!label.isEmpty()) { QFile l(dst + ".tmp/.label"); if (l.open(QIODevice::WriteOnly)) l.write(label.toUtf8()); }
	QDir().rename(dst + ".tmp", dst);
	return {};
}

void SaveManager::backup(const QString &id) {
	const QString from = saveDir(id), root = backupRoot(id);
	run(id, QStringLiteral("Sichere …"), [from, root] {
		const QString err = do_backup(from, root, {});
		return err.isEmpty() ? QStringLiteral("Gesichert.") : err;
	});
}

void SaveManager::restore(const QString &id, const QString &path) {
	const QString cur = saveDir(id), root = backupRoot(id);
	if (QDir::cleanPath(path) == cur) return;
	run(id, QStringLiteral("Spiele zurück …"), [cur, root, path] {
		if (!QFileInfo(path).isDir()) return QStringLiteral("Sicherung nicht gefunden.");
		if (QFileInfo(cur).isDir()) {   // zuerst den aktuellen Stand sichern
			const QString err = do_backup(cur, root, QStringLiteral("vor dem Zurückspielen"));
			if (!err.isEmpty()) return err;
		}
		const QString tmp = cur + ".restore-tmp", old = cur + ".restore-old";
		QDir(tmp).removeRecursively(); QDir(old).removeRecursively();
		if (!copy_tree(path, tmp)) { QDir(tmp).removeRecursively(); return QStringLiteral("Zurückspielen fehlgeschlagen."); }
		QFile::remove(tmp + "/.label");
		if (QFileInfo(cur).isDir() && !QDir().rename(cur, old)) { QDir(tmp).removeRecursively(); return QStringLiteral("Zurückspielen fehlgeschlagen."); }
		if (!QDir().rename(tmp, cur)) { QDir().rename(old, cur); return QStringLiteral("Zurückspielen fehlgeschlagen."); }
		QDir(old).removeRecursively();
		return QStringLiteral("Zurückgespielt. Der vorige Stand ist gesichert.");
	});
}

void SaveManager::remove(const QString &id, const QString &path) {
	if (QDir::cleanPath(path) == saveDir(id)) return;   // den aktuellen Spielstand nie löschen
	const QString root = backupRoot(id), fs = QDir::cleanPath(QDir(m_games).absoluteFilePath(id + "/fs"));
	run(id, QStringLiteral("Lösche …"), [path, root, fs] {
		// nur Einträge, die list() liefert: Sicherungen oder savedata0.<name> im Spielordner
		const QFileInfo fi(QDir::cleanPath(path));
		const bool ok = (fi.absolutePath() == root && !fi.fileName().isEmpty())
		             || (fi.absolutePath() == fs && fi.fileName().startsWith("savedata0."));
		if (!ok) return QStringLiteral("Das lässt sich hier nicht löschen.");
		return QDir(path).removeRecursively() ? QStringLiteral("Gelöscht.") : QStringLiteral("Löschen fehlgeschlagen.");
	});
}
