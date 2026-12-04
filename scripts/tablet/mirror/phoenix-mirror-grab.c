/* phoenix-mirror-grab: den Bildschirm des Tablets abgreifen, für die Spiegelung auf den PC (scripts/mirror.sh).
 *
 * Holt den aktuellen Scanout-Puffer direkt vom Display-Treiber (exynos7885-dpu, /dev/dri/card1) als DMA-BUF, lässt die
 * Mali-GPU ihn verkleinern und drehen (EGL-Image -> GLES-Textur -> FBO) und liest erst das kleine Bild aus. Das volle
 * Bild (1200x1920, 9 MB) mit der CPU aus dem Scanout zu lesen schafft nur ~40 Bilder pro Sekunde (ffmpeg kmsgrab +
 * hwdownload); verkleinert auf der GPU sind 60 möglich. Getaktet wird mit dem VBlank des Displays. Die GPU schreibt
 * gleich YUV in einen linearen GBM-Puffer, den die CPU per mmap liest (glReadPixels entkachelt bei Panfrost auf der
 * CPU aus ungecachtem Speicher und kostet allein ~11 ms); zwei Puffer im Wechsel, gelesen wird ein Bild später.
 * Fehlersuche: MIRROR_STATS=1 (Zeiten je Schritt), MIRROR_TEST=1|2 (Testbild), MIRROR_RAW=1 (gepackte Rohdaten).
 *
 *   doas phoenix-mirror-grab [--size 960x600] [--fps 60] [--rotate auto|right|left|none] > rohbilder
 *
 * Ausgabe: rohe Bilder YUV 4:2:0 (yuv420p, BT.709, begrenzter Bereich), Querformat in --size (Breite durch 8, Höhe
 * durch 2 teilbar) -- für ffmpeg -f rawvideo -pix_fmt yuv420p -s <size>. Die GPU rechnet die Farben gleich um.
 * Drehung "auto": wie das Bild auf dem Panel liegt -- im Spiel /tmp/phoenix-game-rotate, sonst die Drehung von X
 * (xrandr, alle 2 s), sonst "right" (wie das Bootbild). Braucht root (Puffer anderer Programme: DRM_IOCTL_MODE_GETFB2).
 * Bau: scripts/tablet/mirror/build.sh (auf dem Tablet). */
#define _GNU_SOURCE
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <GLES2/gl2ext.h>
#include <errno.h>
#include <fcntl.h>
#include <gbm.h>
#include <libdrm/drm_fourcc.h>
#include <linux/dma-buf.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <xf86drm.h>
#include <xf86drmMode.h>

static PFNEGLCREATEIMAGEKHRPROC eglCreateImageKHR_;
static PFNEGLDESTROYIMAGEKHRPROC eglDestroyImageKHR_;
static PFNGLEGLIMAGETARGETTEXTURE2DOESPROC glEGLImageTargetTexture2DOES_;

static int W = 960, H = 600, FPS = 60;
static char rot_mode[16] = "auto";
static int kms = -1;
static EGLDisplay dpy;

/* Puffer-Zwischenspeicher: je Framebuffer-ID das importierte Bild (X und Spiele wechseln zwischen 2-3 Puffern) */
#define CACHE 12
/* Zwischenspeicher der importierten Puffer. Schlüssel ist der DMA-BUF selbst (Inode), nicht die fb-Nummer: X und die
 * Spiele legen beim Wechsel neue Framebuffer an, und der Kernel vergibt freigewordene Nummern wieder -- nach fb-Nummer
 * allein kam dann ein altes Bild (Dashboard) aus dem Speicher. */
static struct { uint32_t fb; ino_t ino; EGLImageKHR img; GLuint tex; int w, h; uint64_t used; } cache[CACHE];
static uint64_t tick_no;

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec * 1e-9; }

static void close_handles(drmModeFB2Ptr fb) {   /* GetFB2 gibt uns eigene GEM-Handles: wieder schließen */
	for (int i = 0; i < 4; i++) {
		if (!fb->handles[i]) continue;
		int dup = 0;
		for (int j = 0; j < i; j++) if (fb->handles[j] == fb->handles[i]) dup = 1;
		if (!dup) drmCloseBufferHandle(kms, fb->handles[i]);
	}
}

static GLuint import_fb(uint32_t fb_id, int *w, int *h) {
	drmModeFB2Ptr fb = drmModeGetFB2(kms, fb_id);
	if (!fb) return 0;
	if (!fb->handles[0]) { fprintf(stderr, "mirror: keine Puffer-Handles (root nötig)\n"); drmModeFreeFB2(fb); return 0; }
	int fd = -1;
	if (drmPrimeHandleToFD(kms, fb->handles[0], DRM_CLOEXEC | DRM_RDWR, &fd) && drmPrimeHandleToFD(kms, fb->handles[0], DRM_CLOEXEC, &fd)) {
		fprintf(stderr, "mirror: PrimeHandleToFD: %s\n", strerror(errno)); close_handles(fb); drmModeFreeFB2(fb); return 0;
	}
	struct stat st; const ino_t ino = fstat(fd, &st) == 0 ? st.st_ino : 0;
	for (int i = 0; i < CACHE; i++)
		if (cache[i].tex && cache[i].fb == fb_id && cache[i].ino == ino && ino) {
			cache[i].used = tick_no; *w = cache[i].w; *h = cache[i].h;
			close(fd); close_handles(fb); drmModeFreeFB2(fb);
			return cache[i].tex;
		}
	EGLint a[32]; int n = 0;
	a[n++] = EGL_WIDTH; a[n++] = fb->width;
	a[n++] = EGL_HEIGHT; a[n++] = fb->height;
	a[n++] = EGL_LINUX_DRM_FOURCC_EXT; a[n++] = fb->pixel_format;
	a[n++] = EGL_DMA_BUF_PLANE0_FD_EXT; a[n++] = fd;
	a[n++] = EGL_DMA_BUF_PLANE0_OFFSET_EXT; a[n++] = fb->offsets[0];
	a[n++] = EGL_DMA_BUF_PLANE0_PITCH_EXT; a[n++] = fb->pitches[0];
	if ((fb->flags & DRM_MODE_FB_MODIFIERS) && fb->modifier != DRM_FORMAT_MOD_INVALID) {
		a[n++] = EGL_DMA_BUF_PLANE0_MODIFIER_LO_EXT; a[n++] = (EGLint)(fb->modifier & 0xffffffff);
		a[n++] = EGL_DMA_BUF_PLANE0_MODIFIER_HI_EXT; a[n++] = (EGLint)(fb->modifier >> 32);
	}
	a[n++] = EGL_NONE;
	EGLImageKHR img = eglCreateImageKHR_(dpy, EGL_NO_CONTEXT, EGL_LINUX_DMA_BUF_EXT, NULL, a);
	close(fd);
	close_handles(fb);   /* (das EGL-Image hält den Puffer selbst fest) */
	*w = fb->width; *h = fb->height;
	drmModeFreeFB2(fb);
	if (img == EGL_NO_IMAGE_KHR) { fprintf(stderr, "mirror: eglCreateImage 0x%x\n", eglGetError()); return 0; }
	GLuint tex; glGenTextures(1, &tex);
	glBindTexture(GL_TEXTURE_EXTERNAL_OES, tex);
	glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
	glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
	glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
	glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
	glEGLImageTargetTexture2DOES_(GL_TEXTURE_EXTERNAL_OES, img);
	int victim = 0;   /* den am längsten nicht benutzten Platz neu belegen */
	for (int i = 1; i < CACHE; i++) if (cache[i].used < cache[victim].used) victim = i;
	if (cache[victim].tex) { glDeleteTextures(1, &cache[victim].tex); eglDestroyImageKHR_(dpy, cache[victim].img); }
	cache[victim].fb = fb_id; cache[victim].ino = ino; cache[victim].img = img; cache[victim].tex = tex; cache[victim].w = *w; cache[victim].h = *h; cache[victim].used = tick_no;
	return tex;
}

/* Lage des Bildes auf dem Panel: "right" (90° im Uhrzeigersinn, Inhalt oben = Panel rechts), "left" oder "none" */
/* Drehung: die Datei des Spiels wird oft gelesen (billig, ein Spielstart dreht sofort), xrandr nur alle 2 s */
static int read_rotation(void) {
	if (strcmp(rot_mode, "auto")) return !strcmp(rot_mode, "left") ? 2 : !strcmp(rot_mode, "none") ? 0 : 1;
	static int x_rot = -1; static double x_next;
	char buf[32] = "";
	FILE *f = fopen("/tmp/phoenix-game-rotate", "r");
	if (f) { if (!fgets(buf, sizeof buf, f)) buf[0] = 0; fclose(f); }
	if (!strncmp(buf, "left", 4)) return 2;
	if (!strncmp(buf, "right", 5)) return 1;
	if (x_rot >= 0 && now() < x_next) return x_rot;
	x_next = now() + 2.0;
	buf[0] = 0;
	f = popen("xrandr --current 2>/dev/null | awk '$1 == \"DSI-1\" { for (k = 3; k <= NF; k++) { if ($k ~ /^\\(/) break; if ($k ~ /^(left|right|inverted)$/) { print $k; exit } } print \"normal\"; exit }'", "r");
	if (f) { if (!fgets(buf, sizeof buf, f)) buf[0] = 0; pclose(f); }
	x_rot = !strncmp(buf, "left", 4) ? 2 : 1;   /* right, und X hochkant ohne Spiel: wie das Bootbild */
	return x_rot;
}

static GLuint shader(GLenum type, const char *src) {
	GLuint s = glCreateShader(type);
	glShaderSource(s, 1, &src, NULL);
	glCompileShader(s);
	GLint ok; glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
	if (!ok) { char log[1024]; glGetShaderInfoLog(s, sizeof log, NULL, log); fprintf(stderr, "mirror: Shader: %s\n", log); exit(1); }
	return s;
}

static volatile sig_atomic_t stop;
static void on_signal(int s) { (void)s; stop = 1; }

int main(int argc, char **argv) {
	for (int i = 1; i < argc; i++) {
		if (!strcmp(argv[i], "--size") && i + 1 < argc) { if (sscanf(argv[++i], "%dx%d", &W, &H) != 2) return 2; }
		else if (!strcmp(argv[i], "--fps") && i + 1 < argc) FPS = atoi(argv[++i]);
		else if (!strcmp(argv[i], "--rotate") && i + 1 < argc) snprintf(rot_mode, sizeof rot_mode, "%s", argv[++i]);
		else { fprintf(stderr, "Aufruf: %s [--size BxH] [--fps N] [--rotate auto|right|left|none]\n", argv[0]); return 2; }
	}
	if (W <= 0 || H <= 0 || W > 4096 || H > 4096 || W % 8 || H % 2 || FPS <= 0 || FPS > 120) { fprintf(stderr, "mirror: Größe (Breite durch 8, Höhe durch 2 teilbar) oder fps ungültig\n"); return 2; }
	signal(SIGPIPE, on_signal); signal(SIGINT, on_signal); signal(SIGTERM, on_signal);

	kms = open("/dev/dri/card1", O_RDWR | O_CLOEXEC);   /* exynos7885-dpu: das Display */
	if (kms < 0) { perror("mirror: /dev/dri/card1"); return 1; }
	drmSetClientCap(kms, DRM_CLIENT_CAP_UNIVERSAL_PLANES, 1);
	drmModeResPtr res = drmModeGetResources(kms);
	if (!res || res->count_crtcs < 1) { fprintf(stderr, "mirror: keine CRTCs\n"); return 1; }
	const uint32_t crtc_id = res->crtcs[0];
	drmModeFreeResources(res);

	int gpu = open("/dev/dri/renderD128", O_RDWR | O_CLOEXEC);   /* Panfrost: verkleinern und drehen */
	if (gpu < 0) { perror("mirror: renderD128"); return 1; }
	struct gbm_device *gbm = gbm_create_device(gpu);
	PFNEGLGETPLATFORMDISPLAYEXTPROC getdpy = (void *)eglGetProcAddress("eglGetPlatformDisplayEXT");
	dpy = getdpy ? getdpy(EGL_PLATFORM_GBM_KHR, gbm, NULL) : eglGetDisplay((EGLNativeDisplayType)gbm);
	if (!eglInitialize(dpy, NULL, NULL)) { fprintf(stderr, "mirror: eglInitialize 0x%x\n", eglGetError()); return 1; }
	eglBindAPI(EGL_OPENGL_ES_API);
	const EGLint cattr[] = { EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE };   /* (GLES 3: Pixel-Pack-Puffer) */
	EGLContext ctx = eglCreateContext(dpy, EGL_NO_CONFIG_KHR, EGL_NO_CONTEXT, cattr);
	if (ctx == EGL_NO_CONTEXT || !eglMakeCurrent(dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, ctx)) { fprintf(stderr, "mirror: EGL-Kontext 0x%x\n", eglGetError()); return 1; }
	eglCreateImageKHR_ = (void *)eglGetProcAddress("eglCreateImageKHR");
	eglDestroyImageKHR_ = (void *)eglGetProcAddress("eglDestroyImageKHR");
	glEGLImageTargetTexture2DOES_ = (void *)eglGetProcAddress("glEGLImageTargetTexture2DOES");
	if (!eglCreateImageKHR_ || !glEGLImageTargetTexture2DOES_) { fprintf(stderr, "mirror: EGL-Erweiterungen fehlen\n"); return 1; }
	fprintf(stderr, "mirror: %s, %dx%d mit %d fps\n", glGetString(GL_RENDERER), W, H, FPS);

	/* Ziel: das Bild gleich als YUV 4:2:0 (BT.709, begrenzter Bereich), in RGBA-Pixel gepackt -- je Pixel vier
	 * Werte. Breite W/4, Höhe H + H/2: oben die Y-Ebene (Zeile = Bildzeile, W Bytes), darunter je Zeile erst U (W/2
	 * Bytes), dann V. So liest die CPU nur W*H*1,5 Bytes statt W*H*4 und ffmpeg muss nichts umrechnen.
	 * Zwei Ziele im Wechsel: die GPU zeichnet das neue Bild, während das vorige gelesen wird. */
	const int TW = W / 4, TH = H + H / 2;
	/* Die Ziele sind lineare GBM-Puffer, die die CPU direkt liest (mmap des DMA-BUF): glReadPixels entkachelt bei
	 * Panfrost auf der CPU aus ungecachtem Speicher (~11 ms für 864 KB), auch in einen PBO. */
	GLuint out[2], fbo[2];
	struct gbm_bo *bo[2]; const unsigned char *map[2]; int bo_fd[2]; uint32_t stride[2]; size_t map_len[2];
	glGenTextures(2, out); glGenFramebuffers(2, fbo);
	for (int i = 0; i < 2; i++) {
		bo[i] = gbm_bo_create(gbm, TW, TH, GBM_FORMAT_ABGR8888, GBM_BO_USE_RENDERING | GBM_BO_USE_LINEAR);
		if (!bo[i]) { fprintf(stderr, "mirror: gbm_bo_create\n"); return 1; }
		bo_fd[i] = gbm_bo_get_fd(bo[i]); stride[i] = gbm_bo_get_stride(bo[i]);
		map_len[i] = (size_t)stride[i] * TH;
		map[i] = mmap(NULL, map_len[i], PROT_READ, MAP_SHARED, bo_fd[i], 0);
		if (map[i] == MAP_FAILED) { perror("mirror: mmap"); return 1; }
		const EGLint ia[] = { EGL_WIDTH, TW, EGL_HEIGHT, TH, EGL_LINUX_DRM_FOURCC_EXT, DRM_FORMAT_ABGR8888,
			EGL_DMA_BUF_PLANE0_FD_EXT, bo_fd[i], EGL_DMA_BUF_PLANE0_OFFSET_EXT, 0, EGL_DMA_BUF_PLANE0_PITCH_EXT, (EGLint)stride[i],
			EGL_DMA_BUF_PLANE0_MODIFIER_LO_EXT, 0, EGL_DMA_BUF_PLANE0_MODIFIER_HI_EXT, 0, EGL_NONE };
		EGLImageKHR oi = eglCreateImageKHR_(dpy, EGL_NO_CONTEXT, EGL_LINUX_DMA_BUF_EXT, NULL, ia);
		if (oi == EGL_NO_IMAGE_KHR) { fprintf(stderr, "mirror: Ziel-Image 0x%x\n", eglGetError()); return 1; }
		glBindTexture(GL_TEXTURE_2D, out[i]);
		glEGLImageTargetTexture2DOES_(GL_TEXTURE_2D, oi);
		glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
		glBindFramebuffer(GL_FRAMEBUFFER, fbo[i]);
		glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, out[i], 0);
		if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) { fprintf(stderr, "mirror: FBO unvollständig\n"); return 1; }
	}
	/* Zeile 0 des FBO (unten) = erste Zeile des Ergebnisses: glReadPixels liefert sie zuerst. Lage im Querformat-Bild
	 * q = (u, v), v nach unten; right: Quelle s = 1 - v, t = u; left: s = v, t = 1 - u; none: s = u, t = v. Die Quelle
	 * wird bilinear gelesen: bei Faktor 2 (1200x1920 -> 960x600) ist das genau der Mittelwert aus 2x2 Pixeln. */
	const char *vs = "attribute vec2 p; void main() { gl_Position = vec4(p, 0.0, 1.0); }";
	const char *fs =
		"#extension GL_OES_EGL_image_external : require\n"
		"precision highp float; uniform samplerExternalOES src; uniform vec2 size; uniform int rot; uniform int test;\n"
		"vec3 rgb(vec2 q) { if (test == 1) return vec3(q, 0.0);\n"   /* (MIRROR_TEST=1: Verlauf statt Bildschirm) */
		"  vec2 st = rot == 1 ? vec2(1.0 - q.y, q.x) : rot == 2 ? vec2(q.y, 1.0 - q.x) : q; return texture2D(src, st).rgb; }\n"
		"float Y(vec3 c) { return dot(c, vec3(0.1826, 0.6142, 0.0620)) + 16.0 / 255.0; }\n"
		"float U(vec3 c) { return dot(c, vec3(-0.1006, -0.3386, 0.4392)) + 128.0 / 255.0; }\n"
		"float V(vec3 c) { return dot(c, vec3(0.4392, -0.3989, -0.0403)) + 128.0 / 255.0; }\n"
		"void main() {\n"
		"  vec2 f = floor(gl_FragCoord.xy); float x0 = f.x * 4.0;\n"
		"  if (test == 2) { gl_FragColor = vec4(mod(f.x, 256.0) / 255.0, mod(f.y, 256.0) / 255.0, floor(f.y / 256.0) / 255.0, 1.0); return; }\n"
		"  if (f.y < size.y) {\n"   /* Y: vier Bildpixel nebeneinander */
		"    float v = (f.y + 0.5) / size.y;\n"
		"    gl_FragColor = vec4(Y(rgb(vec2((x0 + 0.5) / size.x, v))), Y(rgb(vec2((x0 + 1.5) / size.x, v))),\n"
		"                        Y(rgb(vec2((x0 + 2.5) / size.x, v))), Y(rgb(vec2((x0 + 3.5) / size.x, v))));\n"
		"  } else {\n"                  /* U bzw. V: je ein Wert für 2x2 Bildpixel, Mitte des Blocks */
		"    float r = f.y - size.y; bool isV = x0 >= size.x * 0.5; float c0 = isV ? x0 - size.x * 0.5 : x0;\n"
		"    float v = (2.0 * r + 1.0) / size.y; vec4 o;\n"
		"    vec3 a = rgb(vec2((2.0 * c0 + 1.0) / size.x, v)), b = rgb(vec2((2.0 * c0 + 3.0) / size.x, v));\n"
		"    vec3 c = rgb(vec2((2.0 * c0 + 5.0) / size.x, v)), d = rgb(vec2((2.0 * c0 + 7.0) / size.x, v));\n"
		"    o = isV ? vec4(V(a), V(b), V(c), V(d)) : vec4(U(a), U(b), U(c), U(d));\n"
		"    gl_FragColor = o;\n"
		"  }\n"
		"}\n";
	GLuint prog = glCreateProgram();
	glAttachShader(prog, shader(GL_VERTEX_SHADER, vs));
	glAttachShader(prog, shader(GL_FRAGMENT_SHADER, fs));
	glBindAttribLocation(prog, 0, "p");
	glLinkProgram(prog);
	glUseProgram(prog);
	glUniform1i(glGetUniformLocation(prog, "src"), 0);
	glUniform2f(glGetUniformLocation(prog, "size"), (float)W, (float)H);
	const GLint urot = glGetUniformLocation(prog, "rot");
	glUniform1i(glGetUniformLocation(prog, "test"), getenv("MIRROR_TEST") ? atoi(getenv("MIRROR_TEST")) : 0);
	static const GLfloat quad[] = { -1, -1, 1, -1, -1, 1, 1, 1 };
	glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, quad);
	glEnableVertexAttribArray(0);
	glViewport(0, 0, TW, TH);

	const size_t packed_bytes = (size_t)W * TH, frame_bytes = (size_t)W * H * 3 / 2;
	unsigned char *packed = calloc(1, packed_bytes), *frame = calloc(1, frame_bytes);
	if (!packed || !frame) return 1;
	memset(frame, 16, (size_t)W * H); memset(frame + (size_t)W * H, 128, (size_t)W * H / 2);   /* (schwarz) */
	PFNEGLCREATESYNCKHRPROC createSync = (void *)eglGetProcAddress("eglCreateSyncKHR");
	PFNEGLCLIENTWAITSYNCKHRPROC waitSync = (void *)eglGetProcAddress("eglClientWaitSyncKHR");
	PFNEGLDESTROYSYNCKHRPROC destroySync = (void *)eglGetProcAddress("eglDestroySyncKHR");
	EGLSyncKHR fence[2] = { EGL_NO_SYNC_KHR, EGL_NO_SYNC_KHR };
	int rot = read_rotation();
	double next_rot = now() + 2.0, next = now(), last_report = now();
	const double period = 1.0 / FPS;
	int frames = 0, vblank_ok = !getenv("MIRROR_NOVBLANK"), cur = 0, have_prev = 0;
	double t_wait = 0, t_imp = 0, t_gpu = 0, t_out = 0, t_read = 0, t_draw = 0;
	while (!stop) {
		double t0 = now();
		/* Takt: im VBlank des Displays (60 Hz); bei weniger fps jeden n-ten; ohne VBlank ein fester Zeitgeber */
		if (vblank_ok) {
			drmVBlank vb = { .request = { .type = DRM_VBLANK_RELATIVE, .sequence = (unsigned)(60 / FPS > 0 ? 60 / FPS : 1) } };
			if (drmWaitVBlank(kms, &vb)) vblank_ok = 0;
		}
		if (!vblank_ok) {
			next += period;
			const double d = next - now();
			if (d > 0) { struct timespec ts = { (time_t)d, (long)((d - (time_t)d) * 1e9) }; nanosleep(&ts, NULL); }
			else if (d < -0.1) next = now();
		}
		tick_no++;
		double t1 = now(); t_wait += t1 - t0;
		if (now() > next_rot) { rot = read_rotation(); next_rot = now() + 0.1; }
		drmModeCrtcPtr crtc = drmModeGetCrtc(kms, crtc_id);
		const uint32_t fb_id = crtc ? crtc->buffer_id : 0;
		if (crtc) drmModeFreeCrtc(crtc);
		int sw = 0, sh = 0;
		const GLuint tex = fb_id ? import_fb(fb_id, &sw, &sh) : 0;
		double t2 = now(); t_imp += t2 - t1;
		if (tex) {   /* neues Bild in Ziel cur zeichnen (liegt das Panel-Bild schon quer, nicht drehen) */
			glBindFramebuffer(GL_FRAMEBUFFER, fbo[cur]);
			glUniform1i(urot, sw > sh ? 0 : rot);
			glActiveTexture(GL_TEXTURE0);
			glBindTexture(GL_TEXTURE_EXTERNAL_OES, tex);
			glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
			if (createSync) fence[cur] = createSync(dpy, EGL_SYNC_FENCE_KHR, NULL);   /* (fertig, wenn das Bild im Puffer steht) */
			glFlush();
		}
		const double td = now(); t_draw += td - t2;
		if (have_prev) {   /* das vorige Bild lesen (seine GPU-Arbeit ist längst fertig) und in Ebenen ordnen */
			const int pv = cur ^ 1;
			if (fence[pv] != EGL_NO_SYNC_KHR) { waitSync(dpy, fence[pv], EGL_SYNC_FLUSH_COMMANDS_BIT_KHR, 100000000); destroySync(dpy, fence[pv]); fence[pv] = EGL_NO_SYNC_KHR; }
			struct dma_buf_sync sy = { DMA_BUF_SYNC_START | DMA_BUF_SYNC_READ };
			ioctl(bo_fd[pv], DMA_BUF_IOCTL_SYNC, &sy);
			/* in die gepackte Form (Zeilen ohne Polster) holen: das ist der einzige Lesezugriff auf den Puffer */
			if (stride[pv] == (uint32_t)W) memcpy(packed, map[pv], packed_bytes);
			else for (int r = 0; r < TH; r++) memcpy(packed + (size_t)r * W, map[pv] + (size_t)r * stride[pv], W);
			sy.flags = DMA_BUF_SYNC_END | DMA_BUF_SYNC_READ;
			ioctl(bo_fd[pv], DMA_BUF_IOCTL_SYNC, &sy);
			const unsigned char *src = packed;
			t_read += now() - td;
			const size_t ysz = (size_t)W * H, csz = ysz / 4, half = (size_t)W / 2;
			memcpy(frame, src, ysz);
			for (int r = 0; r < H / 2; r++) {
				memcpy(frame + ysz + (size_t)r * half, src + ysz + (size_t)r * W, half);
				memcpy(frame + ysz + csz + (size_t)r * half, src + ysz + (size_t)r * W + half, half);
			}

		}   /* (kein Puffer: das letzte Bild noch einmal, der Datenstrom bleibt im Takt) */
		if (tex) { have_prev = 1; cur ^= 1; }
		double t3 = now(); t_gpu += t3 - t2;
		size_t off = 0;
		const int raw = getenv("MIRROR_RAW") != NULL;   /* (Fehlersuche: das gepackte Ziel statt der Ebenen) */
		unsigned char *outp = raw ? packed : frame; const size_t outn = raw ? packed_bytes : frame_bytes;
		while (off < outn && !stop) {
			const ssize_t n = write(1, outp + off, outn - off);
			if (n < 0) { if (errno == EINTR) continue; stop = 1; break; }
			off += (size_t)n;
		}
		t_out += now() - t3;
		frames++;
		if (getenv("MIRROR_STATS") && now() - last_report >= 5.0) {
			fprintf(stderr, "mirror: %.1f fps (je Bild: warten %.1f, Import %.1f, Zeichnen %.1f, Lesen %.1f, GPU+Lesen gesamt %.1f, Ausgabe %.1f ms)\n",
			        frames / (now() - last_report), 1e3 * t_wait / frames, 1e3 * t_imp / frames, 1e3 * t_draw / frames, 1e3 * t_read / frames,
			        1e3 * t_gpu / frames, 1e3 * t_out / frames);
			frames = 0; last_report = now(); t_wait = t_imp = t_gpu = t_out = t_read = t_draw = 0;
		}
	}
	return 0;
}
