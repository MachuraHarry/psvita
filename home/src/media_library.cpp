#include "media_library.h"
#include <QCollator>
#include <QDir>
#include <QFileInfo>
#include <QUrl>
#include <algorithm>

MediaLibrary::MediaLibrary(const QString &root, QObject *parent) : QObject(parent), m_root(root) {
	for (const char *sub : { "musik", "videos", "bilder" }) QDir().mkpath(QDir(root).filePath(sub));
	m_debounce.setSingleShot(true);
	m_debounce.setInterval(800);   // (große Dateien kommen in Stücken an: erst nach kurzer Ruhe neu einlesen)
	connect(&m_debounce, &QTimer::timeout, this, &MediaLibrary::rescan);
	connect(&m_watch, &QFileSystemWatcher::directoryChanged, this, [this] { m_debounce.start(); });
	rescan();
}

QVariantList MediaLibrary::scan(const QString &sub, const QStringList &patterns) const {
	const QDir dir(QDir(m_root).filePath(sub));
	QFileInfoList files = dir.entryInfoList(patterns, QDir::Files | QDir::Readable);
	QCollator col; col.setNumericMode(true); col.setCaseSensitivity(Qt::CaseInsensitive);
	std::sort(files.begin(), files.end(), [&](const QFileInfo &a, const QFileInfo &b) { return col.compare(a.fileName(), b.fileName()) < 0; });
	QVariantList out;
	for (const QFileInfo &f : files)
		out << QVariantMap { { "title", f.completeBaseName() }, { "url", QUrl::fromLocalFile(f.absoluteFilePath()) },
		                     { "path", f.absoluteFilePath() }, { "bytes", f.size() } };
	return out;
}

void MediaLibrary::rescan() {
	m_music = scan("musik", { "*.mp3", "*.ogg", "*.opus", "*.flac", "*.wav", "*.m4a", "*.aac" });
	m_videos = scan("videos", { "*.mp4", "*.mkv", "*.webm", "*.mov", "*.avi" });
	m_pictures = scan("bilder", { "*.png", "*.jpg", "*.jpeg", "*.webp", "*.gif", "*.bmp" });
	for (const char *sub : { "musik", "videos", "bilder" }) {
		const QString p = QDir(m_root).filePath(sub);
		if (!m_watch.directories().contains(p) && QFileInfo(p).isDir()) m_watch.addPath(p);
	}
	emit changed();
}
