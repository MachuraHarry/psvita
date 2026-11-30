#pragma once
// Kurzer Aufruf von nmcli, pactl, bluetoothctl, xinput. Läuft nebenher, die Oberfläche bleibt bedienbar.
#include <QProcess>
#include <QProcessEnvironment>
#include <QDir>
#include <QFile>
#include <functional>
#include <memory>

inline void runCmd(QObject *parent, const QString &prog, const QStringList &args,
                   const std::function<void(int, const QString &, const QString &)> &done) {
	auto *p = new QProcess(parent);
	auto env = QProcessEnvironment::systemEnvironment();
	env.insert("LC_ALL", "C");
	p->setProcessEnvironment(env);
	auto once = std::make_shared<bool>(false);
	auto call = [p, done, once](int code) {
		if (*once) return;
		*once = true;
		const QString out = QString::fromUtf8(p->readAllStandardOutput());
		const QString err = QString::fromUtf8(p->readAllStandardError());
		p->deleteLater();
		done(code, out, err);
	};
	// Beim Beenden zerstört Qt noch laufende Prozesse erst nach dem Besitzer (dessen Felder sind dann schon weg) und
	// meldet dabei "finished": der Rückruf darf dann nicht mehr laufen. destroyed kommt vor dem Löschen der Kinder.
	QObject::connect(parent, &QObject::destroyed, p, [once] { *once = true; });
	QObject::connect(p, &QProcess::finished, p, [call](int code, QProcess::ExitStatus) { call(code); });
	QObject::connect(p, &QProcess::errorOccurred, p, [call](QProcess::ProcessError e) {
		if (e == QProcess::FailedToStart) call(127);
	});
	p->start(prog, args);
}

// Fehlermeldung eines Systemprogramms (nmcli, bluetoothctl, pactl) für die Oberfläche: bekannte Fälle verständlich,
// sonst der eigene Satz des Aufrufers. Den Rohtext des Programms zeigt sie nur im Entwicklermodus (~/vita/home/devmode).
inline QString cmdError(const QString &err, const QString &fallback) {
	const QString t = err.trimmed();
	auto has = [&t](const char *s) { return t.contains(QLatin1String(s), Qt::CaseInsensitive); };
	if (has("Not authorized") || has("Insufficient privileges")) return "Keine Berechtigung für diese Aktion.";
	if (has("Secrets were required") || has("psk: property is invalid") || has("802-11-wireless-security"))
		return "Das Passwort stimmt nicht.";
	if (has("No network with SSID")) return "Dieses Netzwerk ist nicht mehr in Reichweite.";
	if (has("timeout") || has("timed out")) return "Keine Antwort. Bitte noch einmal versuchen.";
	if (has("AuthenticationFailed") || has("AuthenticationCanceled") || has("AuthenticationRejected"))
		return "Koppeln abgelehnt. Bitte am Gerät bestätigen und noch einmal versuchen.";
	if (has("not available") || has("Device not found") || has("org.bluez.Error.Failed") || has("Failed to connect"))
		return "Das Gerät antwortet nicht. Ist es eingeschaltet und in der Nähe?";
	if (QFile::exists(QDir::homePath() + "/vita/home/devmode") && !t.isEmpty()) return fallback + " (" + t + ")";
	return fallback + ".";
}
