/* Mali-Leistungszähler über die panfrost-ioctls lesen (unstable_ioctls=Y): zwei Abzüge im Abstand von N Sekunden */
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>
#include "names.h"
struct en { uint32_t enable, counterset; };
struct dump { uint64_t buf_ptr; };
#define IOC_EN _IOW('d', 0x40 + 0x06, struct en)
#define IOC_DUMP _IOW('d', 0x40 + 0x07, struct dump)
static uint32_t a[4096], b[4096];
int main(int argc, char **argv) {
	int secs = argc > 1 ? atoi(argv[1]) : 2, nl2 = argc > 2 ? atoi(argv[2]) : 1, ncores = argc > 3 ? atoi(argv[3]) : 2;
	int fd = open("/dev/dri/renderD128", O_RDWR); if (fd < 0) { perror("open"); return 1; }
	struct en e = {1, 0}; if (ioctl(fd, IOC_EN, &e)) { perror("PERFCNT_ENABLE (unstable_ioctls=Y?)"); return 1; }
	struct dump d = {(uintptr_t)a}; if (ioctl(fd, IOC_DUMP, &d)) { perror("DUMP"); return 1; }
	sleep(secs);
	d.buf_ptr = (uintptr_t)b; if (ioctl(fd, IOC_DUMP, &d)) { perror("DUMP"); return 1; }
	int nblk = 2 + nl2 + ncores;
	for (int k = 0; k < nblk; k++) {
		const char **nm = k == 0 ? n_jm : k == 1 ? n_tiler : k < 2 + nl2 ? n_l2 : n_sc;
		printf("== Block %d (%s)\n", k, k == 0 ? "Front-end" : k == 1 ? "Tiler" : k < 2 + nl2 ? "L2/Speicher" : "Shader-Kern");
		for (int i = 0; i < 64; i++) {
			uint32_t x = a[k * 64 + i], y = b[k * 64 + i];
			if (!nm[i] || (!x && !y)) continue;
			printf("  %-24s %12u %12u  diff %lld\n", nm[i], x, y, (long long)y - x);
		}
	}
	e.enable = 0; ioctl(fd, IOC_EN, &e);
	return 0;
}
