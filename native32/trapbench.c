/* trapbench: was kostet eine UDF-Falle (SIGILL -> Handler -> zurück) im 32-Bit-Prozess auf dem Tablet?
 * Vergleich: normaler Funktionsaufruf und ein echter Systemaufruf (getpid). */
#define _GNU_SOURCE
#include <signal.h>
#include <stdio.h>
#include <time.h>
#include <ucontext.h>
#include <unistd.h>
#include <sys/syscall.h>
static volatile unsigned long n;
static void h(int s, siginfo_t *si, void *u) { ucontext_t *c = u; c->uc_mcontext.arm_pc += 4; n++; (void)s; (void)si; }
__attribute__((noinline)) static int plain(int x) { __asm__ volatile(""); return x + 1; }
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
int main(void) {
	struct sigaction sa = {0}; sa.sa_sigaction = h; sa.sa_flags = SA_SIGINFO; sigaction(SIGILL, &sa, 0);
	enum { N = 200000 };
	double t = now(); for (int i = 0; i < N; i++) __asm__ volatile(".inst 0xe7f000f0"); double trap = (now() - t) / N;
	t = now(); volatile int x = 0; for (int i = 0; i < N * 50; i++) x = plain(x); double call = (now() - t) / (N * 50);
	t = now(); for (int i = 0; i < N; i++) syscall(SYS_getpid); double sys = (now() - t) / N;
	printf("UDF-Falle (Signal):   %6.2f µs\n", trap * 1e6);
	printf("Systemaufruf getpid:  %6.2f µs\n", sys * 1e6);
	printf("Funktionsaufruf:      %6.4f µs\n", call * 1e6);
	printf("=> bei 60 fps (16,7 ms/Frame) passen %.0f Fallen in 10 %% eines Frames\n", 0.00167 / trap);
	return n != N;
}
