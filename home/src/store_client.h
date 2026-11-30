#pragma once
// Store im lokalen Netz: Katalog, Installieren, Löschen, Download-Warteschlange (wie bei der PS5: mehrere Spiele
// nacheinander). Der Download selbst liegt in ~/vita/store-client.py (dieselben Dateien, die vita-native.sh auf das
// Tablet legt); es läuft immer nur ein Auftrag, die übrigen warten in der Reihe.
#include <QAbstractListModel>
#include <QElapsedTimer>
#include <QProcess>
#include <QUrl>

struct StoreEntry {
	QString id, title, version;
	qint64 bytes = 0;
	bool installed = false;
	QUrl icon, keyart, background;
	QVariantList dlcs;
	// Angaben aus dem Katalog: param.sfo im Paket und optional <store>/info/<ID>.json auf dem Laptop
	qint64 added = 0;
	int parental = -1;
	QString region, category, contentId, description, genre, publisher, year;
};

class StoreClient : public QAbstractListModel {
	Q_OBJECT
	Q_PROPERTY(int count READ count NOTIFY countChanged)
	Q_PROPERTY(bool busy READ busy NOTIFY stateChanged)
	Q_PROPERTY(double progress READ progress NOTIFY stateChanged)
	Q_PROPERTY(QString label READ label NOTIFY stateChanged)
	Q_PROPERTY(QString error READ error NOTIFY stateChanged)
	Q_PROPERTY(QString activeId READ activeId NOTIFY stateChanged)
	Q_PROPERTY(QString activeDlc READ activeDlc NOTIFY stateChanged)
	Q_PROPERTY(QString operation READ operation NOTIFY stateChanged)
	Q_PROPERTY(double speed READ speed NOTIFY stateChanged)        // Bytes pro Sekunde (geglättet), 0 = unbekannt
	Q_PROPERTY(double eta READ eta NOTIFY stateChanged)            // Restzeit in Sekunden, -1 = unbekannt
	Q_PROPERTY(double doneBytes READ doneBytes NOTIFY stateChanged)
	Q_PROPERTY(double totalBytes READ totalBytes NOTIFY stateChanged)
	Q_PROPERTY(QVariantList queue READ queue NOTIFY stateChanged)  // wartende Aufträge: {id, dlc, op, title}
	Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)
public:
	enum Role { IdRole = Qt::UserRole + 1, TitleRole, VersionRole, BytesRole, InstalledRole, DlcsRole, IconRole, BackgroundRole,
	            KeyartRole, AddedRole };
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
	QString activeDlc() const { return m_activeDlc; }
	QString operation() const { return m_operation; }
	double speed() const { return m_speed; }
	double eta() const;
	double doneBytes() const { return double(m_done); }
	double totalBytes() const { return double(m_total); }
	QVariantList queue() const;
	int revision() const { return m_revision; }

	Q_INVOKABLE void refresh();
	Q_INVOKABLE void install(const QString &id);
	Q_INVOKABLE void remove(const QString &id);
	Q_INVOKABLE void installDlc(const QString &id, const QString &dlc);
	Q_INVOKABLE void removeDlc(const QString &id, const QString &dlc);
	Q_INVOKABLE void cancel();                                         // laufenden Download abbrechen
	Q_INVOKABLE void dequeue(const QString &id, const QString &dlc = {});   // wartenden Auftrag streichen
	Q_INVOKABLE bool queued(const QString &id, const QString &dlc = {}) const;
	Q_INVOKABLE QVariantMap get(int row) const;
	Q_INVOKABLE QVariantMap byId(const QString &id) const;

signals:
	void countChanged();
	void stateChanged();
	void libraryChanged();
	void revisionChanged();
	// ein Auftrag ist fertig (ok) oder gescheitert; abgebrochene melden sich nicht
	void finished(const QString &id, const QString &dlc, const QString &op, bool ok, const QString &title, const QString &message);

private:
	void enqueue(const QStringList &args);
	void start(const QStringList &args);
	void next();
	void onOut();
	void onFinished(int code, QProcess::ExitStatus status);
	void applyCatalog(const QByteArray &json);
	void fillInstalled();
	void fillArt(StoreEntry &e) const;
	void markInstalled();
	void touch();
	bool isInstalled(const QString &id) const;
	QString titleOf(const QString &id, const QString &dlc) const;
	QString m_root;
	QProcess m_proc;
	QVector<StoreEntry> m_entries;
	QByteArray m_buf;
	bool m_busy = false;
	bool m_catalog = false;
	bool m_cancel = false;
	bool m_catalogPending = false;
	double m_progress = 0;
	int m_revision = 0;
	QString m_label, m_error, m_activeId, m_activeDlc, m_operation;
	QList<QStringList> m_jobs;          // wartende Aufträge (Argumente für store-client.py)
	// Geschwindigkeit: aus den "bytes <fertig> <gesamt>"-Zeilen, gleitend gemittelt
	qint64 m_done = 0, m_total = 0, m_lastBytes = -1;
	double m_speed = 0;
	QElapsedTimer m_clock;
	qint64 m_lastMs = 0;
};
