#include "bluetooth_control.h"
#include "console_proc.h"
#include <memory>

static QString field(const QString &text, const QString &key) {
	for (const QString &line : text.split('\n')) {
		const QString t = line.trimmed();
		if (t.startsWith(key)) return t.section(':', 1).trimmed();
	}
	return {};
}

BluetoothControl::BluetoothControl(QObject *parent) : QObject(parent) {
	connect(&m_timer, &QTimer::timeout, this, [this] { if (!m_busy && !m_scanning) refresh(); });
	m_timer.start(5000);
	refresh();
}

void BluetoothControl::note(const QString &message, const QString &error, bool busy) {
	m_message = message;
	m_error = error;
	m_busy = busy;
	emit changed();
}

void BluetoothControl::refresh() {
	const int gen = ++m_gen;
	runCmd(this, "bluetoothctl", {"show"}, [this, gen](int code, const QString &out, const QString &) {
		if (code != 0 || gen != m_gen) return;
		const bool power = field(out, "Powered:") == "yes";
		const bool disc = field(out, "Discoverable:") == "yes";
		const QString alias = field(out, "Alias:");
		if (power != m_powered || disc != m_discoverable || alias != m_alias) {
			m_powered = power;
			m_discoverable = disc;
			m_alias = alias;
			emit changed();
		}
		if (!m_aliasSet && (alias.startsWith("BlueZ") || alias.isEmpty()) && power) {
			m_aliasSet = true;
			runCmd(this, "bluetoothctl", {"system-alias", "Phoenix"}, [this](int c, const QString &, const QString &) {
				if (c == 0) { m_alias = "Phoenix"; emit changed(); }
			});
		}
	});
	runCmd(this, "bluetoothctl", {"devices"}, [this, gen](int code, const QString &out, const QString &) {
		if (gen != m_gen) return;
		if (code != 0) return;
		QStringList addrs, names;
		for (const QString &line : out.split('\n')) {
			if (!line.startsWith("Device ")) continue;
			const QString rest = line.mid(7);
			const QString addr = rest.section(' ', 0, 0);
			if (addr.isEmpty()) continue;
			addrs << addr;
			names << rest.section(' ', 1);
		}
		if (addrs.isEmpty()) { m_devices.clear(); emit changed(); return; }
		auto left = std::make_shared<int>(addrs.size());
		auto acc = std::make_shared<QVariantList>();
		for (int i = 0; i < addrs.size(); i++) loadInfo(gen, addrs[i], names[i], left, acc);
	});
}

void BluetoothControl::loadInfo(int gen, const QString &address, const QString &name,
                                const std::shared_ptr<int> &left, const std::shared_ptr<QVariantList> &acc) {
	runCmd(this, "bluetoothctl", {"info", address}, [this, gen, address, name, left, acc](int code, const QString &out, const QString &) {
		if (gen != m_gen) return;
		QVariantMap m;
		m["address"] = address;
		m["name"] = name.isEmpty() ? address : name;
		m["paired"] = code == 0 && field(out, "Paired:") == "yes";
		m["connected"] = code == 0 && field(out, "Connected:") == "yes";
		const QString n = field(out, "Name:");
		if (!n.isEmpty()) m["name"] = n;
		*acc << m;
		if (--*left > 0) return;
		m_devices = *acc;
		emit changed();
	});
}

void BluetoothControl::setPowered(bool on) {
	note(on ? "Bluetooth wird eingeschaltet …" : "Bluetooth wird ausgeschaltet …", {}, true);
	runCmd(this, "bluetoothctl", {"power", on ? "on" : "off"}, [this, on](int code, const QString &, const QString &err) {
		if (code != 0) { note({}, cmdError(err, "Bluetooth nicht geschaltet"), false); return; }
		m_powered = on;
		note({}, {}, false);
		if (on) runCmd(this, "bluetoothctl", {"pairable", "on"}, [](int, const QString &, const QString &) {});
		refresh();
	});
}

void BluetoothControl::setDiscoverable(bool on) {
	runCmd(this, "bluetoothctl", {"discoverable", on ? "on" : "off"}, [this, on](int code, const QString &, const QString &err) {
		if (code != 0) { note({}, cmdError(err, "Sichtbarkeit nicht gesetzt"), false); return; }
		m_discoverable = on;
		emit changed();
	});
}

void BluetoothControl::scan() {
	m_scanning = true;
	note("Suche Geräte …", {}, true);
	emit changed();
	runCmd(this, "bluetoothctl", {"pairable", "on"}, [](int, const QString &, const QString &) {});
	runCmd(this, "bluetoothctl", {"--timeout", "8", "scan", "on"}, [this](int code, const QString &, const QString &err) {
		m_scanning = false;
		if (code != 0) { note({}, cmdError(err, "Suche fehlgeschlagen"), false); return; }
		note({}, {}, false);
		refresh();
	});
}

void BluetoothControl::pair(const QString &address) {
	if (address.isEmpty()) return;
	note("Kopple " + address + " …", {}, true);
	runCmd(this, "bluetoothctl", {"--agent", "NoInputNoOutput", "--timeout", "25", "pair", address},
	       [this, address](int code, const QString &, const QString &err) {
		       if (code != 0) { note({}, cmdError(err, "Koppeln fehlgeschlagen"), false); return; }
		       runCmd(this, "bluetoothctl", {"trust", address}, [this, address](int, const QString &, const QString &) {
			       connectDevice(address);
		       });
	       });
}

void BluetoothControl::connectDevice(const QString &address) {
	if (address.isEmpty()) return;
	note("Verbinde " + address + " …", {}, true);
	runCmd(this, "bluetoothctl", {"--timeout", "20", "connect", address}, [this](int code, const QString &, const QString &err) {
		if (code != 0) { note({}, cmdError(err, "Verbinden fehlgeschlagen"), false); return; }
		note("Verbunden", {}, false);
		refresh();
	});
}

void BluetoothControl::disconnectDevice(const QString &address) {
	runCmd(this, "bluetoothctl", {"disconnect", address}, [this](int code, const QString &, const QString &err) {
		if (code != 0) { note({}, cmdError(err, "Trennen fehlgeschlagen"), false); return; }
		note("Getrennt", {}, false);
		refresh();
	});
}

void BluetoothControl::removeDevice(const QString &address) {
	runCmd(this, "bluetoothctl", {"remove", address}, [this](int code, const QString &, const QString &err) {
		if (code != 0) { note({}, cmdError(err, "Gerät nicht entfernt"), false); return; }
		note({}, {}, false);
		refresh();
	});
}
