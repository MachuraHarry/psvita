#pragma once
// Medien für den Reiter "Medien": Dateien aus ~/vita/media/{musik,videos,bilder} (Ordner werden angelegt).
// Je Art eine Liste von { title, url, path, bytes }, nach Name sortiert; ein Ordnerwächter liest bei Änderungen neu.
#include <QFileSystemWatcher>
#include <QObject>
#include <QTimer>
#include <QVariantList>

class MediaLibrary : public QObject {
	Q_OBJECT
	Q_PROPERTY(QVariantList music READ music NOTIFY changed)
	Q_PROPERTY(QVariantList videos READ videos NOTIFY changed)
	Q_PROPERTY(QVariantList pictures READ pictures NOTIFY changed)
	Q_PROPERTY(QString root READ root CONSTANT)
public:
	explicit MediaLibrary(const QString &root, QObject *parent = nullptr);
	QVariantList music() const { return m_music; }
	QVariantList videos() const { return m_videos; }
	QVariantList pictures() const { return m_pictures; }
	QString root() const { return m_root; }
	Q_INVOKABLE void rescan();
signals:
	void changed();
private:
	QVariantList scan(const QString &sub, const QStringList &patterns) const;
	QString m_root;
	QVariantList m_music, m_videos, m_pictures;
	QFileSystemWatcher m_watch;
	QTimer m_debounce;
};
