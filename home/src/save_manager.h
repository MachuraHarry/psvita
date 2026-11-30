#pragma once
// Spielstände: Sicherungen von fs/savedata0 eines Spiels anlegen, auflisten, zurückspielen, löschen.
// Sicherungen liegen in <games>/../saves/<ID>/<yyyy-MM-dd_HH-mm-ss>/ (auf dem Tablet /data/vita/saves, große Partition),
// daneben werden ältere Kopien im Spielordner (fs/savedata0.<name>, z. B. von Messungen) angezeigt und sind
// ebenso zurückspielbar. Kopiert wird in einem Hintergrund-Thread; während dessen ist busy gesetzt.
// Zurückspielen sichert zuerst den aktuellen Stand ("vor dem Zurückspielen"), dann wird über einen Zwischenordner
// getauscht, damit bei einem Abbruch nie ein halber Spielstand übrig bleibt.
#include <QObject>
#include <functional>
#include <QVariantList>

class SaveManager : public QObject {
	Q_OBJECT
	Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
	Q_PROPERTY(QString message READ message NOTIFY messageChanged)
public:
	explicit SaveManager(const QString &gamesRoot, QObject *parent = nullptr);
	bool busy() const { return m_busy; }
	QString message() const { return m_message; }

	// Einträge, neueste zuerst: { path, title, detail, kind ("current" | "backup" | "copy"), bytes }
	// Der erste Eintrag ist der aktuelle Spielstand (kind "current", nicht zurückspielbar), wenn es einen gibt.
	Q_INVOKABLE QVariantList list(const QString &id) const;
	Q_INVOKABLE void backup(const QString &id);
	Q_INVOKABLE void restore(const QString &id, const QString &path);
	Q_INVOKABLE void remove(const QString &id, const QString &path);

signals:
	void busyChanged();
	void messageChanged();
	void listChanged(const QString &id);   // nach jeder Änderung: QML liest list() neu

private:
	void run(const QString &id, const QString &startMsg, std::function<QString()> job);
	void setMessage(const QString &m);
	QString saveDir(const QString &id) const;     // <games>/<id>/fs/savedata0
	QString backupRoot(const QString &id) const;  // <games>/../saves/<id>
	QString m_games;
	bool m_busy = false;
	QString m_message;
};
