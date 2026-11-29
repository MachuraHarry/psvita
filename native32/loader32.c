/* loader32: Prototyp "Vita-Code direkt auf der CPU". Läuft als 32-Bit-ARM-Prozess (arm-linux-musleabihf) auf dem
 * aarch64-Tablet, das AArch32 im Userspace ausführt (CONFIG_COMPAT=y).
 *
 * 1. legt Nativs Speicherabbild (game.img, Format VRIM: recompiler/mkimage.py) an die Original-Vita-Adressen
 * 2. ersetzt jeden Import-Stub (16 Byte, unaufgelöst "mvn r0,#0; bx lr") durch "udf #<index>"
 * 3. springt in module_start: der Spielcode läuft unverändert, nativ
 * 4. jeder Sony-Aufruf landet als SIGILL hier: Name + Argumente protokollieren, vorerst 0 zurückgeben
 *
 * Aufruf: loader32 game.img imports.tsv <module_start hex, Bit 0 = Thumb> [max. Aufrufe]
 * imports.tsv: "<adresse hex>\t<name>" je Zeile (native32/mkimports.py) */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <ucontext.h>
#include <unistd.h>

#define MAX_IMPORTS 4096
static struct { uint32_t addr; char name[64]; unsigned calls; } imp[MAX_IMPORTS];
static int nimp;
static unsigned long total_calls, max_calls = 200;
static struct timespec t_start;

static void die(const char *m) { perror(m); _exit(1); }

/* ARM UDF #imm16: cond=1110 0111 1111 imm12 1111 imm4 */
static uint32_t udf(uint32_t i) { return 0xE7F000F0u | ((i >> 4) & 0xFFF) << 8 | (i & 0xF); }

static void load_image(const char *path) {
	int fd = open(path, O_RDONLY); if (fd < 0) die(path);
	struct stat st; fstat(fd, &st);
	uint8_t *f = mmap(0, st.st_size, PROT_READ, MAP_PRIVATE, fd, 0); if (f == MAP_FAILED) die("mmap image");
	if (memcmp(f, "VRIM", 4)) { fprintf(stderr, "%s: kein VRIM-Abbild\n", path); _exit(1); }
	uint32_t n; memcpy(&n, f + 4, 4); size_t o = 8;
	for (uint32_t i = 0; i < n; i++) {
		uint32_t a, sz, has; memcpy(&a, f + o, 4); memcpy(&sz, f + o + 4, 4); memcpy(&has, f + o + 8, 4); o += 12;
		uint32_t pa = a & ~0xFFFu, end = (a + sz + 0xFFF) & ~0xFFFu;
		void *p = mmap((void *)(uintptr_t)pa, end - pa, PROT_READ | PROT_WRITE | PROT_EXEC,
		               MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
		if (p == MAP_FAILED) { fprintf(stderr, "Block 0x%08x+0x%x: %s\n", a, sz, strerror(errno)); _exit(1); }
		if (has) { memcpy((void *)(uintptr_t)a, f + o, sz); o += sz; }
		fprintf(stderr, "[load] 0x%08x  0x%07x Bytes%s\n", a, sz, has ? "" : " (Null)");
	}
	munmap(f, st.st_size); close(fd);
}

static void load_imports(const char *path) {
	FILE *f = fopen(path, "r"); if (!f) die(path);
	char line[256];
	while (fgets(line, sizeof line, f) && nimp < MAX_IMPORTS) {
		unsigned a; char nm[64];
		if (sscanf(line, "%x\t%63s", &a, nm) != 2) continue;
		imp[nimp].addr = a; snprintf(imp[nimp].name, sizeof imp[nimp].name, "%s", nm);
		uint32_t *stub = (uint32_t *)(uintptr_t)a;
		stub[0] = udf(nimp); stub[1] = udf(nimp); stub[2] = udf(nimp); stub[3] = udf(nimp);
		nimp++;
	}
	fclose(f);
	__builtin___clear_cache((char *)(uintptr_t)0x81000000, (char *)(uintptr_t)0x82000000);
	fprintf(stderr, "[load] %d Import-Stubs durch Fallen ersetzt\n", nimp);
}

/* ---- Minimal-HLE: genug, um den Startcode weiterlaufen zu lassen ---- */
static struct { void *base; uint32_t size; } memblk[256]; static int nmemblk;
static uint32_t tls_slots[0x400];   /* sceKernelGetTLSAddr: ein Wort je Schlüssel (vorerst ein Thread) */
static uint32_t hle(const char *n, mcontext_t *m) {
	if (!strcmp(n, "sceKernelAllocMemBlock")) {   /* (name, type, size, opt) -> UID */
		uint32_t sz = m->arm_r2;
		void *p = mmap(0, sz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
		if (p == MAP_FAILED || nmemblk >= 256) return 0x80020002u;   /* (SCE_KERNEL_ERROR_NO_MEMORY-artig) */
		memblk[nmemblk].base = p; memblk[nmemblk].size = sz;
		fprintf(stderr, "        -> Speicherblock %d: %u MB bei %p\n", nmemblk, sz >> 20, p);
		return 0x10000 + nmemblk++;
	}
	if (!strcmp(n, "sceKernelGetMemBlockBase")) {  /* (uid, void **base) */
		uint32_t k = m->arm_r0 - 0x10000;
		if (k >= (uint32_t)nmemblk) return 0x80020001u;
		*(uint32_t *)(uintptr_t)m->arm_r1 = (uint32_t)(uintptr_t)memblk[k].base; return 0;
	}
	if (!strcmp(n, "sceKernelGetTLSAddr")) return m->arm_r0 < 0x400 ? (uint32_t)(uintptr_t)&tls_slots[m->arm_r0] : 0;
	if (!strcmp(n, "sceKernelGetThreadId")) return 0x40010001u;
	return 0;
}

static double secs(void) {
	struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t);
	return (t.tv_sec - t_start.tv_sec) + (t.tv_nsec - t_start.tv_nsec) / 1e9;
}

static void on_sigill(int sig, siginfo_t *si, void *ucv) {
	ucontext_t *uc = ucv; mcontext_t *m = &uc->uc_mcontext;
	uint32_t pc = m->arm_pc, insn = *(uint32_t *)(uintptr_t)pc;
	if ((insn & 0xFFF000F0u) != 0xE7F000F0u || (m->arm_cpsr & 0x20)) {   /* keine unserer Fallen (oder Thumb-Zustand) */
		fprintf(stderr, "[!] echtes SIGILL bei 0x%08x: 0x%08x (cpsr 0x%08lx)\n", pc, insn, (unsigned long)m->arm_cpsr);
		_exit(4);
	}
	uint32_t i = ((insn >> 8) & 0xFFF) << 4 | (insn & 0xF);
	imp[i].calls++; total_calls++;
	if (imp[i].calls <= 3)
		fprintf(stderr, "[%7.3fs #%lu] %-40s r0=%08lx r1=%08lx r2=%08lx r3=%08lx  <- lr %08lx\n", secs(), total_calls,
		        imp[i].name, m->arm_r0, m->arm_r1, m->arm_r2, m->arm_r3, m->arm_lr);
	if (total_calls >= max_calls) {
		fprintf(stderr, "[stop] %lu Sony-Aufrufe erreicht, %.3f s nativ gelaufen\n", total_calls, secs());
		_exit(0);
	}
	/* erste nachgebaute Sony-Funktionen (HLE), alle anderen: Rückgabe 0 */
	m->arm_r0 = hle(imp[i].name, m);
	uint32_t lr = m->arm_lr;
	m->arm_pc = lr & ~1u;
	if (lr & 1) m->arm_cpsr |= 0x20; else m->arm_cpsr &= ~0x20u;
	(void)sig; (void)si;
}

static void on_crash(int sig, siginfo_t *si, void *ucv) {
	ucontext_t *uc = ucv; mcontext_t *m = &uc->uc_mcontext;
	fprintf(stderr, "[!] Signal %d bei pc=0x%08lx (Adresse 0x%08lx), lr=0x%08lx, nach %lu Sony-Aufrufen, %.3f s\n", sig,
	        (unsigned long)m->arm_pc, (unsigned long)(uintptr_t)si->si_addr, (unsigned long)m->arm_lr, total_calls, secs());
	_exit(3);
}

int main(int argc, char **argv) {
	if (argc < 4) { fprintf(stderr, "Aufruf: %s game.img imports.tsv <module_start hex> [max Aufrufe]\n", argv[0]); return 1; }
	if (argc > 4) max_calls = strtoul(argv[4], 0, 0);
	uint32_t entry = strtoul(argv[3], 0, 16);
	load_image(argv[1]);
	load_imports(argv[2]);

	struct sigaction sa = {0}; sa.sa_flags = SA_SIGINFO | SA_ONSTACK;
	stack_t ss = { .ss_sp = malloc(1 << 16), .ss_size = 1 << 16 }; sigaltstack(&ss, 0);
	sa.sa_sigaction = on_sigill; sigaction(SIGILL, &sa, 0);
	sa.sa_sigaction = on_crash; sigaction(SIGSEGV, &sa, 0); sigaction(SIGBUS, &sa, 0);

	/* eigener 1-MB-Stack für den Spielcode, wie ein Vita-Hauptthread */
	uint8_t *stk = mmap(0, 1 << 20, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_STACK, -1, 0);
	if (stk == MAP_FAILED) die("stack");
	fprintf(stderr, "[run] Sprung nach module_start 0x%08x (%s)\n", entry, entry & 1 ? "Thumb" : "ARM");
	clock_gettime(CLOCK_MONOTONIC, &t_start);
	int (*start)(unsigned, const void *) = (int (*)(unsigned, const void *))(uintptr_t)entry;
	register uintptr_t sp_new __asm__("r4") = (uintptr_t)(stk + (1 << 20) - 64);
	int r;
	__asm__ volatile("mov r5, sp\n\tmov sp, r4\n\tmov r0, #0\n\tmov r1, #0\n\tblx %1\n\tmov sp, r5\n\tmov %0, r0"
	                 : "=r"(r) : "r"(start), "r"(sp_new) : "r0", "r1", "r2", "r3", "r5", "r12", "lr", "memory", "cc");
	fprintf(stderr, "[run] module_start kehrte zurück: %d, %lu Sony-Aufrufe, %.3f s\n", r, total_calls, secs());
	return 0;
}
