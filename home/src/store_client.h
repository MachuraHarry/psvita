#pragma once
// Store im lokalen Netz: Katalog, Installieren, Löschen. Der Download selbst liegt in
// ~/vita/store-client.py (dieselben Dateien, die vita-native.sh auf das Tablet legt).
#include <QAbstractListModel>
#include <QProcess>
#include <QUrl>

struct StoreEntry {
	QString id, title, version;
	qint64 bytes = 0;
	bool installed = false;
	QUrl icon, keyart, background;
	QVariantList dlcs;
};

class StoreClient : public QAbstractListModel {
	Q_OBJECT
	Q_PROPERTY(int count READ count NOTIFY countChanged)
	Q_PROPERTY(bool busy READ busy NOTIFY stateChanged)
	Q_PROPERTY(double progress READ progress NOTIFY stateChanged)
	Q_PROPERTY(QString label READ label NOTIFY stateChanged)
	Q_PROPERTY(QString error READ error NOTIFY stateChanged)
	Q_PROPERTY(QString activeId READ activeId NOTIFY stateChanged)
	Q_PROPERTY(QString operation READ operation NOTIFY stateChanged)
	Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)
public:
	enum Role { IdRole = Qt::UserRole + 1, TitleRole, VersionRole, BytesRole, InstalledRole, DlcsRole, IconRole, BackgroundRole, KeyartRole };
	explicit StoreClient(const QString &gamesRoot, QObject *parent = nullptr);
	int rowCount(const QModelIndex &parent = {}) const override;
	QVariant data(const QModelIndex &index, int role) const override;
	QHash<int, QByteArray> roleNames() const override;
	int count() const { return m_entries.size(); }
	bool busy() const { return m_busy; }
	double progress() const { return m_progress; }
	QString label() const { return m_label; }
	QString error() const { return m_error; }
	QString activeId() const { return m_activeId; }
	QString operation() const { return m_operation; }
	int revision() const { return m_revision; }

	Q_INVOKABLE void refresh();
	Q_INVOKABLE void install(const QString &id);
	Q_INVOKABLE void remove(const QString &id);
	Q_INVOKABLE void installDlc(const QString &id, const QString &dlc);
	Q_INVOKABLE void removeDlc(const QString &id, const QString &dlc);
	Q_INVOKABLE void cancel();
	Q_INVOKABLE QVariantMap get(int row) const;

signals:
	void countChanged();
	void stateChanged();
	void libraryChanged();
	void revisionChanged();

private:
	void start(const QStringList &args);
	void onOut();
	void onFinished(int code, QProcess::ExitStatus status);
	void applyCatalog(const QByteArray &json);
	void fillInstalled();
	void fillArt(StoreEntry &e) const;
	void markInstalled();
	void touch();
	bool isInstalled(const QString &id) const;
	QString m_root;
	QProcess m_proc;
	QVector<StoreEntry> m_entries;
	QByteArray m_buf;
	bool m_busy = false;
	bool m_catalog = false;
	bool m_cancel = false;
	double m_progress = 0;
	int m_revision = 0;
	QString m_label, m_error, m_activeId, m_operation;
	QStringList m_queued;
};
