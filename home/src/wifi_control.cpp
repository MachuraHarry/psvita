#include "wifi_control.h"
#include "console_proc.h"

WifiControl::WifiControl(QObject *parent) : QObject(parent) {
	connect(&m_timer, &QTimer::timeout, this, &WifiControl::refresh);
	m_timer.start(5000);
	refresh();
}

QStringList WifiControl::splitColon(const QString &line) {
	QStringList out;
	QString cur;
	for (int i = 0; i < line.size(); i++) {
		if (line[i] == '\\' && i + 1 < line.size()) { cur += line[++i]; continue; }
		if (line[i] == ':') { out << cur; cur.clear(); continue; }
		cur += line[i];
	}
	out << cur;
	return out;
}

void WifiControl::note(const QString &message, const QString &error, bool busy) {
	m_message = message;
	m_error = error;
	m_busy = busy;
	emit changed();
}

void WifiControl::applyList(const QString &out) {
	QVariantList list;
	QString active;
	for (const QString &line : out.split('\n')) {
		if (line.isEmpty()) continue;
		const QStringList f = splitColon(line);
		if (f.size() < 3) continue;
		const QString ssid = f[1].trimmed();
		if (ssid.isEmpty()) continue;
		const bool on = f[0].contains('*');
		if (on) active = ssid;
		bool seen = false;
		for (const QVariant &v : list) if (v.toMap().value("ssid").toString() == ssid) seen = true;
		if (seen) continue;
		QVariantMap m;
		m["ssid"] = ssid;
		m["signal"] = f[2].toInt();
		m["security"] = f.size() > 3 ? f[3] : QString();
		m["active"] = on;
		m["saved"] = m_saved.contains(ssid);
		list << m;
	}
	m_networks = list;
	m_active = active;
	emit changed();
}

void WifiControl::refresh() {
	runCmd(this, "nmcli", {"-t", "-f", "WIFI", "radio"}, [this](int code, const QString &out, const QString &) {
		if (code != 0) return;
		const bool en = out.trimmed() == "enabled";
		if (en == m_enabled) return;
		m_enabled = en;
		emit changed();
	});
	runCmd(this, "nmcli", {"-t", "-f", "NAME,TYPE", "connection", "show"}, [this](int code, const QString &out, const QString &) {
		if (code != 0) return;
		QStringList saved;
		for (const QString &line : out.split('\n')) {
			const QStringList f = splitColon(line);
			if (f.size() >= 2 && f[1].contains("wireless")) saved << f[0];
		}
		m_saved = saved;
		for (int i = 0; i < m_networks.size(); i++) {
			QVariantMap m = m_networks[i].toMap();
			m["saved"] = m_saved.contains(m.value("ssid").toString());
			m_networks[i] = m;
		}
		emit changed();
	});
	runCmd(this, "nmcli", {"-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "dev", "wifi", "list", "--rescan", "no"},
	       [this](int code, const QString &out, const QString &) {
		       if (code != 0) return;
		       applyList(out);
	       });
}

void WifiControl::scan() {
	note("Suche Netze …", {}, true);
	runCmd(this, "nmcli", {"-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "dev", "wifi", "list", "--rescan", "yes"},
	       [this](int code, const QString &out, const QString &err) {
		       if (code != 0) { note({}, cmdError(err, "WLAN-Suche fehlgeschlagen"), false); return; }
		       applyList(out);
		       note({}, {}, false);
	       });
}

void WifiControl::setEnabled(bool on) {
	note(on ? "WLAN wird eingeschaltet …" : "WLAN wird ausgeschaltet …", {}, true);
	runCmd(this, "nmcli", {"radio", "wifi", on ? "on" : "off"}, [this, on](int code, const QString &, const QString &err) {
		if (code != 0) { note({}, cmdError(err, "WLAN nicht geschaltet"), false); return; }
		m_enabled = on;
		note({}, {}, false);
		refresh();
	});
}

void WifiControl::connectNetwork(const QString &ssid, const QString &password) {
	if (ssid.isEmpty()) return;
	note("Verbinde mit " + ssid + " …", {}, true);
	QStringList args{"dev", "wifi", "connect", ssid};
	if (!password.isEmpty()) args << "password" << password;
	runCmd(this, "nmcli", args, [this, ssid](int code, const QString &, const QString &err) {
		if (code != 0) {
			QString e = cmdError(err, "Verbinden fehlgeschlagen");
			if (e.contains("Secrets were required", Qt::CaseInsensitive) || e.contains("password", Qt::CaseInsensitive))
				e = "Passwort fehlt oder ist falsch.";
			note({}, e, false);
			return;
		}
		m_active = ssid;
		note("Verbunden mit " + ssid, {}, false);
		refresh();
	});
}

void WifiControl::disconnectNetwork() {
	note("Trenne …", {}, true);
	runCmd(this, "nmcli", {"dev", "disconnect", "wlan0"}, [this](int code, const QString &, const QString &err) {
		if (code != 0) { note({}, cmdError(err, "Trennen fehlgeschlagen"), false); return; }
		m_active.clear();
		note("Getrennt", {}, false);
		refresh();
	});
}

void WifiControl::forget(const QString &ssid) {
	if (ssid.isEmpty()) return;
	note("Entferne " + ssid + " …", {}, true);
	runCmd(this, "nmcli", {"connection", "delete", ssid}, [this](int code, const QString &, const QString &err) {
		if (code != 0) { note({}, cmdError(err, "Netz nicht entfernt"), false); return; }
		note({}, {}, false);
		refresh();
	});
}
