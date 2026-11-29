#include "system_status.h"
#include <QDir>
#include <QFile>
#include <QNetworkInterface>

static QString read_line(const QString &path) {
	QFile f(path);
	if (!f.open(QIODevice::ReadOnly)) return {};
	return QString::fromUtf8(f.readLine()).trimmed();
}

SystemStatus::SystemStatus(QObject *parent) : QObject(parent) {
	connect(&m_timer, &QTimer::timeout, this, &SystemStatus::refresh);
	m_timer.start(5000);
	refresh();
}

void SystemStatus::refresh() {
	int bat = -1; bool chg = false;
	// die erste Stromquelle mit "capacity" (auf dem SM-T510: s2mu005-fg), Ladezustand aus "status"
	const QDir ps("/sys/class/power_supply");
	for (const QString &n : ps.entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
		const QString cap = read_line(ps.filePath(n + "/capacity"));
		if (bat < 0 && !cap.isEmpty()) bat = cap.toInt();
		const QString st = read_line(ps.filePath(n + "/status"));
		if (st == "Charging" || st == "Full") chg = true;
	}
	bool wifi = false; QString ip;
	for (const QNetworkInterface &i : QNetworkInterface::allInterfaces()) {
		if (!i.name().startsWith("wlan") || !(i.flags() & QNetworkInterface::IsRunning)) continue;
		for (const QNetworkAddressEntry &a : i.addressEntries())
			if (a.ip().protocol() == QAbstractSocket::IPv4Protocol) { wifi = true; ip = a.ip().toString(); }
	}
	if (bat != m_battery || chg != m_charging || wifi != m_wifi || ip != m_ip) {
		m_battery = bat; m_charging = chg; m_wifi = wifi; m_ip = ip;
		emit changed();
	}
}
