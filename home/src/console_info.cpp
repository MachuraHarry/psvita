#include "console_info.h"
#include "console_proc.h"
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QSysInfo>
#include <QVariant>
#include <fcntl.h>
#include <linux/input.h>
#include <sys/ioctl.h>
#include <sys/statvfs.h>
#include <unistd.h>

static bool testBit(const unsigned long *bits, int n) {
	return (bits[n / (8 * sizeof(long))] >> (n % (8 * sizeof(long)))) & 1;
}

static void disk(const char *path, qint64 *total, qint64 *free) {
	struct statvfs s {};
	if (statvfs(path, &s) != 0) return;
	*total = (qint64)s.f_blocks * (qint64)s.f_frsize;
	*free = (qint64)s.f_bavail * (qint64)s.f_frsize;
}

ConsoleInfo::ConsoleInfo(QObject *parent) : QObject(parent) {
	m_host = QSysInfo::machineHostName();
	m_kernel = QSysInfo::kernelVersion();
	QFile os("/etc/os-release");
	if (os.open(QIODevice::ReadOnly)) {
		while (!os.atEnd()) {
			const QString line = QString::fromUtf8(os.readLine()).trimmed();
			if (!line.startsWith("PRETTY_NAME=")) continue;
			m_os = line.mid(12).remove('"');
		}
	}
	connect(&m_timer, &QTimer::timeout, this, &ConsoleInfo::refresh);
	m_timer.start(3000);
	refresh();
}

void ConsoleInfo::refresh() {
	int cpu = -1, gpu = -1, bat = -1;
	const QDir therm("/sys/class/thermal");
	for (const QString &n : therm.entryList({"thermal_zone*"}, QDir::Dirs | QDir::NoDotAndDotDot)) {
		QFile tf(therm.filePath(n + "/type")), vf(therm.filePath(n + "/temp"));
		if (!tf.open(QIODevice::ReadOnly) || !vf.open(QIODevice::ReadOnly)) continue;
		const QString type = QString::fromUtf8(tf.readLine()).trimmed();
		const int c = QString::fromUtf8(vf.readLine()).trimmed().toInt() / 1000;
		if (type == "cpu-thermal") cpu = c;
		else if (type == "gpu-thermal") gpu = c;
		else if (type == "s2mu005-fg") bat = c;
	}
	qint64 rt = m_rootTotal, rf = m_rootFree, dt = m_dataTotal, df = m_dataFree;
	disk("/", &rt, &rf);
	disk("/data", &dt, &df);

	QVariantList pads;
	const QStringList events = QDir("/dev/input").entryList({"event*"}, QDir::System);
	for (const QString &name : events) {
		const QString path = "/dev/input/" + name;
		const int fd = ::open(path.toLocal8Bit().constData(), O_RDONLY | O_NONBLOCK | O_CLOEXEC);
		if (fd < 0) continue;
		unsigned long keys[(KEY_MAX + 1) / (8 * sizeof(long)) + 1] = {};
		ioctl(fd, EVIOCGBIT(EV_KEY, sizeof keys), keys);
		char nm[128] = {};
		ioctl(fd, EVIOCGNAME(sizeof nm - 1), nm);
		::close(fd);
		if (!testBit(keys, BTN_SOUTH)) continue;
		QVariantMap m;
		m["name"] = QString::fromUtf8(nm);
		m["path"] = path;
		pads << m;
	}

	const bool same = cpu == m_cpu && gpu == m_gpu && bat == m_bat && rt == m_rootTotal && rf == m_rootFree
	                  && dt == m_dataTotal && df == m_dataFree && pads == m_pads;
	if (same) return;
	m_cpu = cpu; m_gpu = gpu; m_bat = bat;
	m_rootTotal = rt; m_rootFree = rf; m_dataTotal = dt; m_dataFree = df;
	m_pads = pads;
	emit changed();
}

void ConsoleInfo::toDesktop() {
	QFile f(QDir::homePath() + "/vita/home/.to-desktop");
	if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) f.write("1\n");
	QCoreApplication::quit();
}

void ConsoleInfo::power(const QString &action) {
	if (action != "off" && action != "reboot") return;
	runCmd(this, "doas", {"/usr/local/sbin/nativ-power", action}, [this](int code, const QString &, const QString &err) {
		if (code == 0) return;
		const QString t = err.trimmed();
		QString msg = t.isEmpty() ? QString("Konnte nicht schalten.") : t;
		if (t.contains("Authentication required", Qt::CaseInsensitive) || t.contains("password", Qt::CaseInsensitive))
			msg = "Keine Berechtigung für diese Aktion.";
		emit powerFailed(msg);
	});
}
