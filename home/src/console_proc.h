#pragma once
// Kurzer Aufruf von nmcli, pactl, bluetoothctl, xinput. Läuft nebenher, die Oberfläche bleibt bedienbar.
#include <QProcess>
#include <QProcessEnvironment>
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

inline QString cmdError(const QString &err, const QString &fallback) {
	const QString t = err.trimmed();
	if (t.contains("Not authorized", Qt::CaseInsensitive) || t.contains("Insufficient privileges", Qt::CaseInsensitive))
		return "Keine Berechtigung für diese Aktion.";
	return t.isEmpty() ? fallback : t;
}
