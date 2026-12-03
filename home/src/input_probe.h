#pragma once
#include <QFile>
#include <QList>
#include <QString>

// Ist /dev/input/<event> ein Gamepad (hat BTN_SOUTH)? Aus sysfs gelesen, ohne das Gerät zu öffnen: jedes close() eines
// evdev-Geräts wartet im Kernel 20-45 ms (gemessen 2026-12-03 auf dem SM-T510), und die Abfragen laufen alle paar
// Sekunden im Thread der Oberfläche -- das Dashboard stand dabei regelmäßig 200-300 ms still.
inline bool inputIsGamepad(const QString &event, QString *name = nullptr) {
	const QString base = "/sys/class/input/" + event + "/device/";
	QFile cf(base + "capabilities/key");
	if (!cf.open(QIODevice::ReadOnly)) return false;
	const QList<QByteArray> words = cf.readAll().trimmed().split(' ');   // Hex-Wörter zu je 64 Bit, das höchste zuerst
	const int bit = 0x130;   // BTN_SOUTH
	const int idx = words.size() - 1 - bit / 64;
	if (idx < 0 || !((words[idx].toULongLong(nullptr, 16) >> (bit % 64)) & 1)) return false;
	if (name) {
		QFile nf(base + "name");
		*name = nf.open(QIODevice::ReadOnly) ? QString::fromUtf8(nf.readAll()).trimmed() : QString();
	}
	return true;
}
