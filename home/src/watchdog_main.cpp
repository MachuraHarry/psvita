// phoenix-watchdog: Notbremse für laufende Spiele, ohne Fenster (ersetzt das rote Touch-Kreuz vita-guard).
//
//   phoenix-watchdog <spiel-pid>        (home/session.sh startet es neben jedem Spiel)
//
// Liest alle Eingabegeräte mit Guide-Taste (BTN_MODE: Steam-Taste, Xbox-Taste, "home" des Handy-Pads) und Tastaturen
// mit F12 mit -- passiv, ohne EVIOCGRAB: das Spiel bekommt dieselben Ereignisse (ein kurzer Druck auf Guide öffnet dort
// das Spielmenü der Runtime). Guide 3 s gehalten oder F12 gedrückt: SIGTERM an das Spiel, nach 3 s SIGKILL -- auch wenn
// das Spiel hängt und sein Menü nicht mehr öffnet, wie "Erzwungenes Beenden" bei einer Konsole.
// Neue Geräte (Controller eingeschaltet) werden alle 2 s gesucht. Endet, wenn das Spiel endet.
#include <linux/input.h>
#include <fcntl.h>
#include <poll.h>
#include <sys/ioctl.h>
#include <signal.h>
#include <unistd.h>
#include <dirent.h>
#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <string>
#include <vector>

static const int HOLD_MS = 3000, KILL_WAIT_MS = 3000, RESCAN_MS = 2000;

struct Dev { std::string path; int fd; bool modeDown; long long downAt; };

static long long nowMs() {
	timespec t; clock_gettime(CLOCK_MONOTONIC, &t);
	return (long long)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

static bool hasKey(int fd, int code) {
	unsigned long bits[(KEY_MAX + 1) / (8 * sizeof(long)) + 1] = {};
	if (ioctl(fd, EVIOCGBIT(EV_KEY, sizeof bits), bits) < 0) return false;
	return (bits[code / (8 * sizeof(long))] >> (code % (8 * sizeof(long)))) & 1;
}

static void scan(std::vector<Dev> &devs) {
	DIR *d = opendir("/dev/input");
	if (!d) return;
	while (dirent *e = readdir(d)) {
		if (strncmp(e->d_name, "event", 5)) continue;
		std::string p = std::string("/dev/input/") + e->d_name;
		bool known = false;
		for (const Dev &x : devs) if (x.path == p) known = true;
		if (known) continue;
		int fd = open(p.c_str(), O_RDONLY | O_NONBLOCK | O_CLOEXEC);
		if (fd < 0) continue;
		if (!hasKey(fd, BTN_MODE) && !hasKey(fd, KEY_F12)) { close(fd); continue; }
		char name[128] = "?";
		ioctl(fd, EVIOCGNAME(sizeof name), name);
		fprintf(stderr, "[watchdog] %s: %s\n", p.c_str(), name);
		devs.push_back({p, fd, false, 0});
	}
	closedir(d);
}

static bool alive(pid_t pid) { return kill(pid, 0) == 0 || errno == EPERM; }

static void forceQuit(pid_t game, const char *why) {
	fprintf(stderr, "[watchdog] %s: Spiel %d wird beendet\n", why, (int)game);
	kill(game, SIGTERM);
	for (long long t0 = nowMs(); nowMs() - t0 < KILL_WAIT_MS && alive(game);) usleep(50000);
	if (alive(game)) { fprintf(stderr, "[watchdog] reagiert nicht: SIGKILL\n"); kill(game, SIGKILL); }
}

int main(int argc, char **argv) {
	if (argc != 2) { fprintf(stderr, "Nutzung: phoenix-watchdog <spiel-pid>\n"); return 2; }
	const pid_t game = (pid_t)atoi(argv[1]);
	if (game <= 1) { fprintf(stderr, "[watchdog] keine gültige Spiel-PID\n"); return 2; }
	std::vector<Dev> devs;
	scan(devs);
	long long lastScan = nowMs();
	while (alive(game)) {
		std::vector<pollfd> pf;
		for (const Dev &x : devs) pf.push_back({x.fd, POLLIN, 0});
		poll(pf.data(), pf.size(), 200);
		const long long now = nowMs();
		for (size_t i = 0; i < devs.size(); i++) {
			Dev &x = devs[i];
			if (pf[i].revents & (POLLERR | POLLHUP | POLLNVAL)) { close(x.fd); x.fd = -1; continue; }
			input_event ev[64];
			ssize_t n;
			while ((n = read(x.fd, ev, sizeof ev)) > 0) {
				for (size_t k = 0; k < (size_t)n / sizeof(input_event); k++) {
					if (ev[k].type != EV_KEY) continue;
					if (ev[k].code == BTN_MODE) {
						if (ev[k].value == 1 && !x.modeDown) { x.modeDown = true; x.downAt = now; }
						else if (ev[k].value == 0) x.modeDown = false;
					} else if (ev[k].code == KEY_F12 && ev[k].value == 1) {
						forceQuit(game, "F12");
						return 0;
					}
				}
			}
			if (n < 0 && errno == ENODEV) { close(x.fd); x.fd = -1; continue; }
			if (x.modeDown && now - x.downAt >= HOLD_MS) { forceQuit(game, "Guide gehalten"); return 0; }
		}
		for (size_t i = devs.size(); i-- > 0;) if (devs[i].fd < 0) devs.erase(devs.begin() + i);
		if (now - lastScan >= RESCAN_MS) { scan(devs); lastScan = now; }
	}
	return 0;
}
