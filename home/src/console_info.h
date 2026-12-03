#pragma once
// Energie, Speicher, angeschlossene Controller und der Weg zurück zum Desktop.
#include <QObject>
#include <QVariantList>
#include <QTimer>

class ConsoleInfo : public QObject {
	Q_OBJECT
	// Was die Konsole zeigt: ihr Name, die Systemsoftware (~/vita/home/system-version, beim Bau geschrieben), und ob der
	// Entwicklermodus an ist (~/vita/home/devmode; 7x auf die Version tippen). Nur im Entwicklermodus zeigt die Oberfläche
	// Hostname, Betriebssystem, Kernel, den Weg zum Desktop und Protokolle.
	Q_PROPERTY(QString consoleName READ consoleName NOTIFY changed)
	Q_PROPERTY(QString systemVersion READ systemVersion NOTIFY changed)   // "0.5 Beta" (home/VERSION)
	Q_PROPERTY(QString systemBuild READ systemBuild NOTIFY changed)       // Bau: Datum und Commit (zweite Zeile)
	Q_PROPERTY(bool devMode READ devMode NOTIFY changed)
	// Leistungsanzeige (Entwicklermodus): an/aus (~/vita/home/perf-overlay; gilt auch im Spiel, home/session.sh) und die
	// Werte dafür, jede Sekunde, solange sie an ist: CPU-Last, GPU-Last (Panfrost-fdinfo dieses Prozesses, braucht
	// profiling=1: phoenix-power gpuprof), Takte, Arbeitsspeicher, Akku
	Q_PROPERTY(bool perfOverlay READ perfOverlay NOTIFY changed)
	Q_PROPERTY(int settingsRevision READ settingsRevision NOTIFY settingsChanged)   // (zählt bei setGameSetting: QML liest gameSetting() neu)
	Q_PROPERTY(QString perfText READ perfText NOTIFY perfChanged)
	Q_PROPERTY(QString hostname READ hostname NOTIFY changed)
	Q_PROPERTY(QString os READ os NOTIFY changed)
	Q_PROPERTY(QString kernel READ kernel NOTIFY changed)
	Q_PROPERTY(int cpuTemp READ cpuTemp NOTIFY statsChanged)
	Q_PROPERTY(int gpuTemp READ gpuTemp NOTIFY statsChanged)
	Q_PROPERTY(int batteryTemp READ batteryTemp NOTIFY statsChanged)
	Q_PROPERTY(qint64 rootTotal READ rootTotal NOTIFY statsChanged)
	Q_PROPERTY(qint64 rootFree READ rootFree NOTIFY statsChanged)
	Q_PROPERTY(qint64 dataTotal READ dataTotal NOTIFY statsChanged)
	Q_PROPERTY(qint64 dataFree READ dataFree NOTIFY statsChanged)
	Q_PROPERTY(bool rootLow READ rootLow NOTIFY rootLowChanged)
	Q_PROPERTY(QVariantList pads READ pads NOTIFY padsChanged)
public:
	explicit ConsoleInfo(QObject *parent = nullptr);
	QString consoleName() const { return m_name; }
	QString systemVersion() const { return m_version; }
	QString systemBuild() const { return m_build; }
	bool devMode() const { return m_dev; }
	bool perfOverlay() const { return m_perf; }
	int settingsRevision() const { return m_rev; }
	QString perfText() const { return m_perfText; }
	Q_INVOKABLE void setPerfOverlay(bool on);
	Q_INVOKABLE void setDevMode(bool on);
	Q_INVOKABLE void setConsoleName(const QString &name);   // ~/vita/home/console-name (Einstellungen > System)
	// gemeinsame Spiel-Einstellungen (~/vita/home/settings.ini, "schlüssel = wert", liest die Runtime beim Spielstart):
	// game_language, aspect, shoulder_buttons
	Q_INVOKABLE QString gameSetting(const QString &key, const QString &fallback) const;
	Q_INVOKABLE void setGameSetting(const QString &key, const QString &value);
	QString hostname() const { return m_host; }
	QString os() const { return m_os; }
	QString kernel() const { return m_kernel; }
	int cpuTemp() const { return m_cpu; }
	int gpuTemp() const { return m_gpu; }
	int batteryTemp() const { return m_bat; }
	qint64 rootTotal() const { return m_rootTotal; }
	qint64 rootFree() const { return m_rootFree; }
	qint64 dataTotal() const { return m_dataTotal; }
	qint64 dataFree() const { return m_dataFree; }
	bool rootLow() const { return m_rootFree >= 0 && m_rootFree < 300LL * 1024 * 1024; }
	QVariantList pads() const { return m_pads; }

	Q_INVOKABLE void refresh();
	Q_INVOKABLE void toDesktop();
	// "off" fährt herunter, "reboot" startet neu. Braucht doas ohne Passwort (scripts/tablet/phoenix-power).
	Q_INVOKABLE void power(const QString &action);
signals:
	// getrennt, damit eine Temperatur, die sich um ein Grad bewegt, nicht alles neu aufbaut, was an Name, Entwicklermodus
	// oder der Controller-Liste hängt (die Einstellungsliste baute sich sonst alle 3 s neu: ~100 ms Stillstand)
	void statsChanged();
	void rootLowChanged();
	void padsChanged();
	void settingsChanged();
	void changed();
	void powerFailed(const QString &message);
	void perfChanged();
private:
	QString m_host, m_os, m_kernel, m_name, m_version, m_build;
	bool m_dev = false, m_perf = false;
	int m_rev = 0;
	QString m_perfText;
	QTimer m_perfTimer;
	unsigned long long m_cpuBusy = 0, m_cpuAll = 0, m_gpuF = 0, m_gpuV = 0;
	qint64 m_gpuT = 0;
	void samplePerf();
	int m_cpu = -1, m_gpu = -1, m_bat = -1;
	qint64 m_rootTotal = -1, m_rootFree = -1, m_dataTotal = -1, m_dataFree = -1;
	QVariantList m_pads;
	QTimer m_timer;
};
