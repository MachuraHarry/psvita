#include "notify_server.h"
#include "toast_window.h"
#include "level_window.h"
#include <QCryptographicHash>
#include <QDBusArgument>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QUrl>
#include <fcntl.h>
#include <linux/input.h>
#include <sys/ioctl.h>
#include <unistd.h>

static const int HISTORY_MAX = 60;

NotifyServer::NotifyServer(QObject *parent) : QObject(parent), m_toast(new ToastWindow) {
	m_dir = QDir::homePath() + "/vita/home";
	QDir().mkpath(m_dir + "/notify-icons");
	load();
	connect(m_toast, &ToastWindow::done, this, &NotifyServer::showNext);
	// Ton: aus den Ressourcen in eine Datei, die paplay abspielen kann
	QFile snd(":/sounds/notify.wav");
	if (snd.open(QIODevice::ReadOnly)) { QFile out("/tmp/phoenix-notify.wav"); if (out.open(QIODevice::WriteOnly)) out.write(snd.readAll()); }
	connect(&m_padTimer, &QTimer::timeout, this, &NotifyServer::watchPads);
	m_padTimer.start(2500);
	watchPads();
	connect(&m_powerTimer, &QTimer::timeout, this, &NotifyServer::watchPower);
	m_powerTimer.start(20000);
	watchPower();
}

// ---- Verlauf ----
void NotifyServer::load() {
	QFile f(m_dir + "/notifications.json");
	if (!f.open(QIODevice::ReadOnly)) return;
	m_history = QJsonDocument::fromJson(f.readAll()).array();
	for (const auto &v : m_history) m_next = qMax(m_next, uint(v.toObject().value("id").toDouble()) + 1);
}

void NotifyServer::save() const {
	const QString path = m_dir + "/notifications.json";
	QFile f(path + ".tmp");
	if (!f.open(QIODevice::WriteOnly)) return;
	f.write(QJsonDocument(m_history).toJson(QJsonDocument::Compact));
	f.close();
	QFile::remove(path);
	f.rename(path);
}

QString NotifyServer::storeIcon(const QImage &img) const {
	if (img.isNull()) return {};
	const QImage small = img.scaled(128, 128, Qt::KeepAspectRatio, Qt::SmoothTransformation);
	QByteArray raw(reinterpret_cast<const char *>(small.constBits()), small.sizeInBytes());
	const QString name = QString::fromLatin1(QCryptographicHash::hash(raw, QCryptographicHash::Sha1).toHex().left(16)) + ".png";
	const QString path = m_dir + "/notify-icons/" + name;
	if (!QFileInfo::exists(path)) small.save(path);
	return path;
}

// image-data (iiibiiay): Breite, Höhe, Zeilenlänge, Alpha, Bits je Kanal, Kanäle, Daten
static QImage decode_image(const QVariant &v) {
	if (!v.canConvert<QDBusArgument>()) return {};
	const QDBusArgument arg = v.value<QDBusArgument>();
	int w = 0, h = 0, stride = 0, bps = 0, ch = 0; bool alpha = false; QByteArray data;
	arg.beginStructure();
	arg >> w >> h >> stride >> alpha >> bps >> ch >> data;
	arg.endStructure();
	if (w <= 0 || h <= 0 || bps != 8 || data.size() < stride * h) return {};
	const QImage img(reinterpret_cast<const uchar *>(data.constData()), w, h, stride, alpha || ch == 4 ? QImage::Format_RGBA8888 : QImage::Format_RGB888);
	return img.copy();
}

uint NotifyServer::notify(const QString &app, uint replaces, const QString &icon, const QString &title, const QString &body,
                          const QVariantMap &hints, int timeout) {
	Item it;
	it.id = replaces ? replaces : m_next++;
	it.app = app; it.title = title; it.body = body; it.timeout = timeout;
	// Symbol: image-data (Bild im Aufruf), sonst ein Pfad oder file://-URL
	for (const char *k : { "image-data", "image_data", "icon_data" })
		if (hints.contains(k)) { it.icon = decode_image(hints.value(k)); if (!it.icon.isNull()) break; }
	QString path = hints.value("image-path").toString();
	if (path.isEmpty()) path = icon;
	if (it.icon.isNull() && !path.isEmpty()) {
		const QString local = path.startsWith("file://") ? QUrl(path).toLocalFile() : path;
		if (QFileInfo(local).isFile()) it.icon.load(local);
	}
	it.iconPath = storeIcon(it.icon);
	// in den Verlauf (eine ersetzte Meldung an ihrem alten Platz entfernen)
	for (int i = 0; i < m_history.size(); i++) if (uint(m_history[i].toObject().value("id").toDouble()) == it.id) { m_history.removeAt(i); break; }
	QJsonObject o { { "id", double(it.id) }, { "app", app }, { "title", title }, { "body", body }, { "icon", it.iconPath },
	                { "time", QDateTime::currentDateTime().toString(Qt::ISODate) }, { "read", false } };
	m_history.prepend(o);
	while (m_history.size() > HISTORY_MAX) m_history.removeLast();
	save();
	// Toast: "transient"/leise Meldungen (urgency 0 mit timeout 0) trotzdem zeigen -- auf der Konsole gibt es nichts anderes
	m_queue.enqueue(it);
	if (!m_toast->busy()) showNext();
	return it.id;
}

void NotifyServer::showNext() {
	if (m_queue.isEmpty()) return;
	const Item it = m_queue.dequeue();
	m_toast->present(it.app, it.title, it.body, it.icon, it.timeout);
	QProcess::startDetached("paplay", { "/tmp/phoenix-notify.wav" });
}

void NotifyServer::close(uint id) {
	for (int i = 0; i < m_queue.size(); i++) if (m_queue[i].id == id) { m_queue.removeAt(i); break; }
	emit NotificationClosed(id, 3);
}

void NotifyServer::markAllRead() {
	for (int i = 0; i < m_history.size(); i++) { QJsonObject o = m_history[i].toObject(); o["read"] = true; m_history[i] = o; }
	save();
}

void NotifyServer::remove(uint id) {
	for (int i = 0; i < m_history.size(); i++) if (uint(m_history[i].toObject().value("id").toDouble()) == id) { m_history.removeAt(i); break; }
	save();
}

void NotifyServer::clear() { m_history = QJsonArray(); save(); }

// ---- eigene Meldungen ----
static bool test_bit(const unsigned long *bits, int n) { return (bits[n / (8 * sizeof(long))] >> (n % (8 * sizeof(long)))) & 1; }

// Controller: jedes Eingabegerät mit BTN_SOUTH (wie das Dashboard). Das virtuelle Handy-Gamepad besteht dauerhaft;
// ob ein Handy verbunden ist, meldet vita-pad.py selbst (notify-send).
void NotifyServer::watchPads() {
	QHash<QString, QString> now;
	for (const QString &name : QDir("/dev/input").entryList({ "event*" }, QDir::System)) {
		const QString path = "/dev/input/" + name;
		const int fd = ::open(path.toLocal8Bit().constData(), O_RDONLY | O_NONBLOCK | O_CLOEXEC);
		if (fd < 0) continue;
		unsigned long keys[(KEY_MAX + 1) / (8 * sizeof(long)) + 1] = {};
		ioctl(fd, EVIOCGBIT(EV_KEY, sizeof keys), keys);
		if (test_bit(keys, BTN_SOUTH)) {
			char nm[128] = {}; ioctl(fd, EVIOCGNAME(sizeof nm - 1), nm);
			const QString n = QString::fromUtf8(nm);
			if (!n.contains("vita-pad")) now.insert(path, n);
		}
		::close(fd);
	}
	if (m_padsKnown) {
		for (auto it = now.begin(); it != now.end(); ++it)
			if (!m_pads.contains(it.key())) notify("Controller", 0, {}, QStringLiteral("Controller verbunden"), it.value(), {}, 4000);
		for (auto it = m_pads.begin(); it != m_pads.end(); ++it)
			if (!now.contains(it.key())) notify("Controller", 0, {}, QStringLiteral("Controller getrennt"), it.value(), {}, 4000);
	}
	m_pads = now;
	m_padsKnown = true;
}

// Akku: Laden an/aus, Quick Charge oder Normal, Warnungen bei 20, 10 und 5 %
void NotifyServer::watchPower() {
	int cap = -1, charging = -1, limitUa = -1;
	for (const QString &d : QDir("/sys/class/power_supply").entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
		const QString base = "/sys/class/power_supply/" + d;
		QFile t(base + "/type");
		if (!t.open(QIODevice::ReadOnly) || t.readAll().trimmed() != "Battery") continue;
		QFile c(base + "/capacity"), s(base + "/status");
		if (c.open(QIODevice::ReadOnly)) cap = c.readAll().trimmed().toInt();
		if (s.open(QIODevice::ReadOnly)) { const QByteArray st = s.readAll().trimmed(); charging = st == "Charging" || st == "Full"; }
		break;
	}
	QFile lim("/sys/class/power_supply/s2mu005-charger/input_current_limit");
	if (lim.open(QIODevice::ReadOnly)) limitUa = lim.readAll().trimmed().toInt();
	if (cap < 0) return;
	/* Über 1,5 A hat der Lader einen stärkeren 5-V-Vertrag angenommen. Darunter bleibt es Normal. */
	const int fast = charging && limitUa > 1500000 ? 1 : 0;
	const bool modeChanged = charging && m_lastFast >= 0 && fast != m_lastFast;
	if ((m_lastCharging >= 0 && charging != m_lastCharging) || modeChanged) {
		QString title, body;
		if (!charging) {
			title = QStringLiteral("Ladekabel getrennt");
			body = QStringLiteral("Akku %1 %").arg(cap);
		} else if (fast) {
			title = QStringLiteral("Schnellladen");
			body = QStringLiteral("Quick Charge · Akku %1 %").arg(cap);
		} else {
			title = QStringLiteral("Wird geladen");
			body = QStringLiteral("Normal · Akku %1 %").arg(cap);
		}
		notify("System", 0, {}, title, body, {}, 3500);
	}
	if (charging) m_lowWarned = 101;
	else for (int level : { 20, 10, 5 })
		if (cap <= level && m_lowWarned > level) {
			m_lowWarned = level;
			notify("System", 0, {}, QStringLiteral("Akku schwach"), QStringLiteral("Noch %1 % – bitte bald laden.").arg(cap), {}, 8000);
			break;
		}
	m_lastCharging = charging;
	m_lastFast = charging ? fast : -1;
	m_lastBattery = cap;
}

// ---- D-Bus ----
FdoNotifyAdaptor::FdoNotifyAdaptor(NotifyServer *s) : QDBusAbstractAdaptor(s), m_s(s) {
	connect(s, &NotifyServer::NotificationClosed, this, &FdoNotifyAdaptor::NotificationClosed);
	connect(s, &NotifyServer::ActionInvoked, this, &FdoNotifyAdaptor::ActionInvoked);
}
QStringList FdoNotifyAdaptor::GetCapabilities() { return { "body", "icon-static", "persistence" }; }
QString FdoNotifyAdaptor::GetServerInformation(QString &vendor, QString &version, QString &specVersion) {
	vendor = "Phoenix"; version = "1.0"; specVersion = "1.2";
	return "phoenix-notify";
}
uint FdoNotifyAdaptor::Notify(const QString &app_name, uint replaces_id, const QString &app_icon, const QString &summary,
                              const QString &body, const QStringList &, const QVariantMap &hints, int expire_timeout) {
	return m_s->notify(app_name, replaces_id, app_icon, summary, body, hints, expire_timeout);
}
void FdoNotifyAdaptor::CloseNotification(uint id) { m_s->close(id); }

void NotifyServer::showLevel(const QString &kind, int percent) {
	if (!m_level) m_level = new LevelWindow;
	m_level->showLevel(kind, percent);
}
