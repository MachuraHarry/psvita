#include "console_info.h"
#include "console_proc.h"
#include <QCoreApplication>
#include <QDateTime>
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
	const QString home = QDir::homePath() + "/vita/home/";
	auto firstLine = [](const QString &path) {
		QFile f(path);
		return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readLine()).trimmed() : QString();
	};
	m_name = firstLine(home + "console-name");
	if (m_name.isEmpty()) m_name = QStringLiteral("Phoenix");
	m_version = firstLine(home + "system-version");
	if (m_version.isEmpty()) m_version = QStringLiteral("–");
	m_dev = QFile::exists(home + "devmode");
	m_perf = QFile::exists(home + "perf-overlay");
	connect(&m_perfTimer, &QTimer::timeout, this, &ConsoleInfo::samplePerf);
	if (m_dev && m_perf) { m_perfTimer.start(1000); QTimer::singleShot(100, this, &ConsoleInfo::samplePerf); }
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

void ConsoleInfo::setPerfOverlay(bool on) {
	const QString path = QDir::homePath() + "/vita/home/perf-overlay";
	if (on) { QFile f(path); if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) f.write("1\n"); }
	else QFile::remove(path);
	m_perf = QFile::exists(path);
	// GPU-Last: Panfrost zählt die Zeit pro Engine erst mit profiling=1 (root, phoenix-power gpuprof)
	runCmd(this, "doas", {"-n", "/usr/local/sbin/phoenix-power", "gpuprof", m_perf ? "on" : "off"}, [](int, const QString &, const QString &) {});
	if (m_perf && m_dev) { m_perfTimer.start(1000); samplePerf(); } else m_perfTimer.stop();
	emit changed();
}

static long readNum(const QString &path) {
	QFile f(path);
	return f.open(QIODevice::ReadOnly) ? QString::fromLatin1(f.readLine()).trimmed().toLong() : -1;
}

void ConsoleInfo::samplePerf() {
	// CPU: Anteil nicht-untätiger Zeit seit dem letzten Mal (/proc/stat, erste Zeile)
	QString cpu = "–";
	{
		QFile f("/proc/stat");
		if (f.open(QIODevice::ReadOnly)) {
			const QStringList v = QString::fromLatin1(f.readLine()).simplified().split(' ');
			unsigned long long all = 0, idle = 0;
			for (int i = 1; i < v.size(); i++) { all += v[i].toULongLong(); if (i == 4 || i == 5) idle += v[i].toULongLong(); }
			const unsigned long long busy = all - idle;
			if (m_cpuAll && all > m_cpuAll) cpu = QString::number(qRound(100.0 * double(busy - m_cpuBusy) / double(all - m_cpuAll))) + " %";
			m_cpuAll = all; m_cpuBusy = busy;
		}
	}
	// GPU: Fragment- und Vertex/Tiler-Zeit aller DRM-Dateien dieses Prozesses (ns)
	unsigned long long fr = 0, vt = 0;
	for (const QString &n : QDir("/proc/self/fdinfo").entryList(QDir::Files)) {
		QFile f("/proc/self/fdinfo/" + n);
		if (!f.open(QIODevice::ReadOnly)) continue;
		for (const QByteArray &l : f.readAll().split('\n')) {
			if (l.startsWith("drm-engine-fragment:")) fr += l.mid(20).trimmed().split(' ').value(0).toULongLong();
			else if (l.startsWith("drm-engine-vertex-tiler:")) vt += l.mid(24).trimmed().split(' ').value(0).toULongLong();
		}
	}
	const qint64 now = QDateTime::currentMSecsSinceEpoch();
	QString gpu = "–";
	if (m_gpuT && now > m_gpuT && (fr || vt)) {
		const double dt = double(now - m_gpuT) * 1e6;
		gpu = QString("F %1 · V %2 %").arg(qRound(100.0 * double(fr - m_gpuF) / dt)).arg(qRound(100.0 * double(vt - m_gpuV) / dt));
	}
	m_gpuF = fr; m_gpuV = vt; m_gpuT = now;
	long gpuHz = -1;
	for (const QString &d : QDir("/sys/class/devfreq").entryList(QDir::Dirs | QDir::NoDotAndDotDot))
		if (d.contains("gpu")) { gpuHz = readNum("/sys/class/devfreq/" + d + "/cur_freq"); break; }
	const long little = readNum("/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq");
	long big = -1; for (int c = 7; c > 0 && big < 0; c--) big = readNum(QString("/sys/devices/system/cpu/cpu%1/cpufreq/scaling_cur_freq").arg(c));
	long total = -1, avail = -1;
	{ QFile m("/proc/meminfo"); if (m.open(QIODevice::ReadOnly)) for (const QByteArray &l : m.readAll().split('\n')) {
		if (l.startsWith("MemTotal:")) total = l.mid(9).trimmed().split(' ').value(0).toLong();
		else if (l.startsWith("MemAvailable:")) avail = l.mid(13).trimmed().split(' ').value(0).toLong(); } }
	long rss = -1;
	{ QFile s("/proc/self/statm"); if (s.open(QIODevice::ReadOnly)) rss = QString::fromLatin1(s.readAll()).split(' ').value(1).toLong() * 4; }
	const long cap = readNum("/sys/class/power_supply/battery/capacity"), bt = readNum("/sys/class/power_supply/battery/temp");
	auto num = [](long v, long div, const char *unit) { return v < 0 ? QString("–") : QString::number(v / div) + unit; };
	m_perfText = QString("CPU  %1   %2 / %3   %4\n").arg(cpu, num(little, 1000, ""), num(big, 1000, " MHz"), num(m_cpu, 1, " °C"))
	           + QString("GPU  %1   %2   %3\n").arg(gpu, num(gpuHz, 1000000, " MHz"), num(m_gpu, 1, " °C"))
	           + QString("RAM  %1 / %2   Dashboard %3\n").arg(num(total - avail, 1024, ""), num(total, 1024, " MB"), num(rss, 1024, " MB"))
	           + QString("Akku  %1   %2").arg(num(cap, 1, " %"), num(bt, 10, " °C"));
	emit perfChanged();
}

QString ConsoleInfo::gameSetting(const QString &key, const QString &fallback) const {
	QFile f(QDir::homePath() + "/vita/home/settings.ini");
	if (!f.open(QIODevice::ReadOnly)) return fallback;
	for (const QByteArray &raw : f.readAll().split('\n')) {
		const QString l = QString::fromUtf8(raw).trimmed();
		if (l.startsWith('#') || !l.contains('=')) continue;
		if (l.section('=', 0, 0).trimmed() == key) return l.section('=', 1).trimmed();
	}
	return fallback;
}

void ConsoleInfo::setGameSetting(const QString &key, const QString &value) {
	const QString path = QDir::homePath() + "/vita/home/settings.ini";
	QStringList lines;
	{ QFile f(path); if (f.open(QIODevice::ReadOnly)) lines = QString::fromUtf8(f.readAll()).split('\n'); }
	bool done = false;
	for (QString &l : lines) {
		const QString t = l.trimmed();
		if (!t.startsWith('#') && t.contains('=') && t.section('=', 0, 0).trimmed() == key) { l = key + " = " + value; done = true; }
	}
	if (!done) { while (!lines.isEmpty() && lines.last().isEmpty()) lines.removeLast(); lines << key + " = " + value << QString(); }
	QFile f(path + ".neu");
	if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) { f.write(lines.join('\n').toUtf8()); f.close(); QFile::remove(path); QFile::rename(path + ".neu", path); }
	m_rev++;
	emit changed();
}

void ConsoleInfo::setConsoleName(const QString &name) {
	const QString n = name.simplified().left(32);
	if (n.isEmpty()) return;
	QFile f(QDir::homePath() + "/vita/home/console-name");
	if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) f.write(n.toUtf8() + "\n");
	m_name = n;
	emit changed();
}

void ConsoleInfo::setDevMode(bool on) {
	const QString path = QDir::homePath() + "/vita/home/devmode";
	if (on) { QFile f(path); if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) f.write("1\n"); }
	else QFile::remove(path);
	m_dev = QFile::exists(path);
	if (m_dev && m_perf) { m_perfTimer.start(1000); samplePerf(); } else m_perfTimer.stop();
	emit changed();
}

void ConsoleInfo::toDesktop() {
	QFile f(QDir::homePath() + "/vita/home/.to-desktop");
	if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) f.write("1\n");
	QCoreApplication::quit();
}

void ConsoleInfo::power(const QString &action) {
	if (action != "off" && action != "reboot") return;
	runCmd(this, "doas", {"/usr/local/sbin/phoenix-power", action}, [this](int code, const QString &, const QString &err) {
		if (code == 0) return;
		const QString t = err.trimmed();
		QString msg = t.isEmpty() ? QString("Konnte nicht schalten.") : t;
		if (t.contains("Authentication required", Qt::CaseInsensitive) || t.contains("password", Qt::CaseInsensitive))
			msg = "Keine Berechtigung für diese Aktion.";
		emit powerFailed(msg);
	});
}
