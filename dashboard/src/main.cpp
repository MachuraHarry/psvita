// PS-Vita-Dashboard fürs Tablet: SDL3-GPU + Dear ImGui, 32 Bit über rt32.
// Startet Spiele aus ~/vita/games/<ID>/ über deren start-native.sh (direkt)
// oder start.sh (rekompiliert). Der Session-Wrapper startet dieses Menü neu,
// wenn das Spiel vorbei ist; deshalb schreibt das Menü nur eine Anfragedatei.
#include <SDL3/SDL.h>
#include "imgui.h"
#include "backends/imgui_impl_sdl3.h"
#include "backends/imgui_impl_sdlgpu3.h"
#include "games.h"
#include <algorithm>
#include <cfloat>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cerrno>
#include <cstring>
#include <ctime>
#include <string>
#include <sys/stat.h>
#include <unistd.h>
#include <vector>

// PS5-artige Palette: dunkler blauer Grund, kühler Akzent, helle Schrift.
namespace C {
const ImVec4 top(0.035f, 0.065f, 0.125f, 1), bottom(0.008f, 0.014f, 0.035f, 1);
const ImVec4 accent(0.20f, 0.57f, 1.00f, 1), cyan(0.20f, 0.88f, 0.96f, 1);
const ImVec4 text(0.94f, 0.96f, 1.00f, 1), muted(0.57f, 0.64f, 0.76f, 1);
const ImVec4 card(0.055f, 0.090f, 0.155f, 1), card_hi(0.090f, 0.155f, 0.265f, 1);
const ImVec4 amber(1.00f, 0.74f, 0.26f, 1);
inline ImU32 u(const ImVec4 &c, float a = 1) { return ImGui::ColorConvertFloat4ToU32(ImVec4(c.x, c.y, c.z, c.w * a)); }
}

static SDL_GPUDevice *g_dev = nullptr;
static std::vector<Game> g_games;
static std::vector<SDL_GPUTexture *> g_icons;
static SDL_GPUTexture *g_blank = nullptr;
static std::string g_req, g_font;
static int g_sel = 0;
static float g_scroll = 0, g_fps = 60, g_axis_cooldown = 0;
static bool g_native_mode = true, g_want_exit = false;
static std::vector<SDL_FRect> g_rects;   // Kartenbereiche der letzten Zeichnung, für Touch-Eingaben
static Uint64 g_last_tap = 0;

static std::string exe_dir() {
	char buf[4096];
	ssize_t n = readlink("/proc/self/exe", buf, sizeof(buf) - 1);
	if (n < 0) return ".";
	buf[n] = 0;
	std::string p(buf);
	size_t s = p.rfind('/');
	return s == std::string::npos ? "." : p.substr(0, s);
}

static SDL_GPUTexture *upload_rgba(const unsigned char *px, int w, int h) {
	SDL_GPUTextureCreateInfo ti = {};
	ti.type = SDL_GPU_TEXTURETYPE_2D;
	ti.format = SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;
	ti.usage = SDL_GPU_TEXTUREUSAGE_SAMPLER;
	ti.width = (uint32_t)w; ti.height = (uint32_t)h;
	ti.layer_count_or_depth = 1; ti.num_levels = 1;
	SDL_GPUTexture *tex = SDL_CreateGPUTexture(g_dev, &ti);
	if (!tex) { fprintf(stderr, "[dashboard] Textur: %s\n", SDL_GetError()); return nullptr; }

	SDL_GPUTransferBufferCreateInfo bi = {};
	bi.usage = SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD;
	bi.size = (uint32_t)(w * h * 4);
	SDL_GPUTransferBuffer *tb = SDL_CreateGPUTransferBuffer(g_dev, &bi);
	if (!tb) { fprintf(stderr, "[dashboard] Transferpuffer: %s\n", SDL_GetError()); SDL_ReleaseGPUTexture(g_dev, tex); return nullptr; }
	void *dst = SDL_MapGPUTransferBuffer(g_dev, tb, false);
	memcpy(dst, px, (size_t)w * h * 4);
	SDL_UnmapGPUTransferBuffer(g_dev, tb);

	SDL_GPUCommandBuffer *cb = SDL_AcquireGPUCommandBuffer(g_dev);
	if (cb) {
		SDL_GPUCopyPass *cp = SDL_BeginGPUCopyPass(cb);
		SDL_GPUTextureTransferInfo src = {};
		src.transfer_buffer = tb; src.pixels_per_row = (uint32_t)w; src.rows_per_layer = (uint32_t)h;   // (Pixel, nicht Bytes: mit w*4 kam nur ein Viertel des Bildes an)
		SDL_GPUTextureRegion reg = {};
		reg.texture = tex; reg.w = (uint32_t)w; reg.h = (uint32_t)h; reg.d = 1;
		SDL_UploadToGPUTexture(cp, &src, &reg, false);
		SDL_EndGPUCopyPass(cp);
		SDL_SubmitGPUCommandBuffer(cb);
	}
	SDL_ReleaseGPUTransferBuffer(g_dev, tb);
	return tex;
}

static void text_fit(ImDrawList *dl, ImVec2 p, float maxw, const char *s, ImU32 col, float fs) {
	const char *rem = nullptr;
	ImGui::GetFont()->CalcTextSizeA(fs, maxw, 0, s, nullptr, &rem);
	size_t n = rem ? (size_t)(rem - s) : strlen(s);
	std::string t(s, n);
	dl->AddText(nullptr, fs, p, col, t.c_str());
}

static void request_launch(const Game &g) {
	if (!g.native_ready && !g.recomp_ready) return;   // nicht startklar: Menü bleibt stehen
	const char *mode = (g_native_mode && g.native_ready) ? "native" : "recomp";
	if (!g.native_ready) mode = "recomp";
	if (!g.recomp_ready) mode = "native";
	FILE *f = fopen(g_req.c_str(), "w");
	if (!f) { fprintf(stderr, "[dashboard] %s: %s\n", g_req.c_str(), strerror(errno)); return; }
	fprintf(f, "%s %s\n", g.id.c_str(), mode);
	fclose(f);
	fprintf(stderr, "[dashboard] Starte %s (%s), Karte %d\n", g.id.c_str(), mode, g_sel);
	g_want_exit = true;
}

static void select_delta(int d) {
	if (g_games.empty()) return;
	const int n = (int)g_games.size();
	g_sel = (g_sel + d) % n;
	if (g_sel < 0) g_sel += n;
	g_native_mode = g_games[g_sel].native_ready;
}

static void toggle_mode() {
	if (g_games.empty()) return;
	const Game &g = g_games[g_sel];
	if (g.native_ready && g.recomp_ready) g_native_mode = !g_native_mode;
	else g_native_mode = g.native_ready;
}

static void tap_at(float px, float py) {
	const Uint64 now = SDL_GetTicksNS();
	if (now - g_last_tap < 80000000ull) return;   // SDL liefert für einen Tap manchmal Maus + Finger
	g_last_tap = now;
	for (int i = 0; i < (int)g_rects.size(); i++) {
		const SDL_FRect &r = g_rects[i];
		if (px < r.x || px > r.x + r.w || py < r.y || py > r.y + r.h) continue;
		fprintf(stderr, "[dashboard] Tap bei %.0f,%.0f auf Karte %d (Rect %.0f..%.0f), ausgewählt %d\n",
		        px, py, i, r.x, r.x + r.w, g_sel);
		if (i == g_sel) request_launch(g_games[i]);
		else { g_sel = i; g_native_mode = g_games[i].native_ready; }
		return;
	}
}

static void build_ui() {
	ImGuiIO &io = ImGui::GetIO();
	const float W = io.DisplaySize.x, H = io.DisplaySize.y;
	const float s = std::clamp(H / 800.0f, 0.75f, 1.6f), pad = 34 * s;
	ImDrawList *dl = ImGui::GetWindowDrawList();

	dl->AddRectFilledMultiColor(ImVec2(0, 0), ImVec2(W, H), C::u(C::top), C::u(C::top), C::u(C::bottom), C::u(C::bottom));
	// zwei dezente Lichttupfen, wie eine regulierte Hintergrundbeleuchtung
	dl->AddCircleFilled(ImVec2(W * 0.20f, H * 0.10f), H * 0.55f, C::u(C::accent, 0.055f), 40);
	dl->AddCircleFilled(ImVec2(W * 0.88f, H * 0.92f), H * 0.45f, C::u(C::cyan, 0.035f), 40);

	// Kopfzeile
	text_fit(dl, ImVec2(pad, 26 * s), W - 2 * pad, "PS VITA", C::u(C::accent), 30 * s);
	float tw = ImGui::GetFont()->CalcTextSizeA(30 * s, FLT_MAX, 0, "PS VITA").x;
	text_fit(dl, ImVec2(pad + tw + 14 * s, 36 * s), W - 2 * pad, "D A S H B O A R D   ·   N A T I V", C::u(C::muted), 14 * s);
	{
		time_t t = time(nullptr); char clock[16] = "--:--";
		strftime(clock, sizeof clock, "%H:%M", localtime(&t));
		float cw = ImGui::GetFont()->CalcTextSizeA(20 * s, FLT_MAX, 0, clock).x;
		dl->AddText(nullptr, 20 * s, ImVec2(W - pad - cw, 32 * s), C::u(C::text), clock);
	}
	dl->AddLine(ImVec2(pad, 78 * s), ImVec2(W - pad, 78 * s), C::u(C::accent, 0.28f), 1.5f * s);

	const int n = (int)g_games.size();
	if (n == 0) {
		dl->AddText(nullptr, 24 * s, ImVec2(W * 0.5f - 190 * s, H * 0.44f), C::u(C::text), "Keine Spiele gefunden");
		dl->AddText(nullptr, 16 * s, ImVec2(W * 0.5f - 250 * s, H * 0.44f + 38 * s), C::u(C::muted),
		            "Spiele nach ~/vita/games/<TITEL-ID>/ kopieren (vita-deploy.sh / vita-native.sh).");
		return;
	}
	if (g_sel < 0) g_sel = 0;
	if (g_sel >= n) g_sel = n - 1;

	// Kartenreihe: eine shared Scroll-Position, jede Karte skaliert zur Auswahl hin.
	const float cardW = std::min(W * 0.29f, 430 * s), cardH = cardW * 0.60f, gap = 20 * s;
	const float step = cardW * 0.76f + gap, cy = H * 0.46f - cardH * 0.5f;
	g_scroll += ((float)g_sel - g_scroll) * std::clamp(io.DeltaTime * 9.0f, 0.0f, 1.0f);
	g_rects.clear();
	for (int i = 0; i < n; i++) {
		const float d = (float)i - g_scroll;
		const float k = std::clamp(1.0f - std::fabs(d) * 0.13f, 0.70f, 1.0f);
		const float w = cardW * k, h = cardH * k;
		const float x = W * 0.5f + d * step - w * 0.5f, y = cy + (cardH - h) * 0.5f;
		if (x > W || x + w < 0) continue;
		g_rects.push_back({x, y, w, h});
		const bool on = i == g_sel;
		ImGui::PushID(i);
		ImGui::SetCursorScreenPos(ImVec2(x, y));
		ImGui::InvisibleButton("card", ImVec2(w, h));   // nur für Hover; Tap kommt unten aus SDL
		const bool hover = ImGui::IsItemHovered();
		ImGui::PopID();
		const ImVec2 p0(x, y), p1(x + w, y + h);
		dl->AddRectFilled(p0, p1, C::u(on ? C::card_hi : C::card, 0.98f), 14 * s);
		SDL_GPUTexture *tex = i < (int)g_icons.size() ? g_icons[i] : g_blank;
		if (tex) {
			// quadratisches icon0.png auf das Kartenformat zuschneiden (cover, nicht stauchen)
			float u0 = 0, v0 = 0, u1 = 1, v1 = 1;
			const float src = (float)g_games[i].icon_w / std::max(1, g_games[i].icon_h);
			const float dst = w / h;
			if (src > 0 && src < dst) { v0 = (1 - src / dst) * 0.5f; v1 = 1 - v0; }
			else if (src > dst) { u0 = (1 - dst / src) * 0.5f; u1 = 1 - u0; }
			dl->AddImage((ImTextureID)(intptr_t)tex, p0, p1, ImVec2(u0, v0), ImVec2(u1, v1));
		}
		dl->AddRectFilledMultiColor(ImVec2(p0.x, p1.y - h * 0.48f), p1,
		                            C::u(C::bottom, 0), C::u(C::bottom, 0), C::u(C::bottom, 0.94f), C::u(C::bottom, 0.94f));
		if (on) for (int k = 4; k >= 1; k--)
			dl->AddRect(ImVec2(p0.x - k, p0.y - k), ImVec2(p1.x + k, p1.y + k), C::u(C::accent, 0.035f * (5 - k)), 16 * s, 0, 2 * s);
		dl->AddRect(p0, p1, C::u(on ? C::accent : hover ? C::cyan : C::muted, on || hover ? 0.95f : 0.30f),
		            14 * s, 0, on ? 3 * s : 1.2f * s);

		// Status-Badge oben links
		const char *badge = g_games[i].native_ready && g_games[i].recomp_ready ? "BEIDE"
		                  : g_games[i].native_ready ? "DIREKT" : g_games[i].recomp_ready ? "REKOMP" : "KEIN START";
		const ImVec4 bc = g_games[i].needs_rebuild ? C::amber : C::accent;
		const float fs = 12 * s, bw = ImGui::GetFont()->CalcTextSizeA(fs, FLT_MAX, 0, badge).x + 18 * s, bh = 23 * s;
		dl->AddRectFilled(ImVec2(p0.x + 12 * s, p0.y + 12 * s), ImVec2(p0.x + 12 * s + bw, p0.y + 12 * s + bh), C::u(bc, 0.90f), bh * 0.5f);
		dl->AddText(nullptr, fs, ImVec2(p0.x + 21 * s, p0.y + 12 * s + (bh - ImGui::GetFont()->CalcTextSizeA(fs, FLT_MAX, 0, badge).y) * 0.5f),
		            C::u(C::bottom), badge);
		text_fit(dl, ImVec2(p0.x + 14 * s, p1.y - 36 * s), w - 28 * s, g_games[i].title.c_str(), C::u(C::text), 17 * s);
		if (on) text_fit(dl, ImVec2(p0.x + 14 * s, p1.y - 18 * s), w - 28 * s,
		                 (g_games[i].id + "  ·  v" + g_games[i].version).c_str(), C::u(C::muted), 12 * s);
	}

	// Detail- und Aktionsbereich
	const Game &g = g_games[g_sel];
	const float iy = H * 0.78f;
	ImGui::SetCursorScreenPos(ImVec2(pad, iy));
	ImGui::PushStyleColor(ImGuiCol_Text, C::u(C::text));
	ImGui::PushFont(nullptr, 30 * s); ImGui::TextUnformatted(g.title.c_str()); ImGui::PopFont();
	ImGui::SetCursorScreenPos(ImVec2(pad, iy + 40 * s));
	ImGui::PushStyleColor(ImGuiCol_Text, C::u(C::muted));
	ImGui::Text("%s   ·   v%s   ·   %s", g.id.c_str(), g.version.empty() ? "?" : g.version.c_str(),
	            g.needs_rebuild ? "nachbauen nötig (missed_functions.txt)" : "startklar");
	ImGui::PopStyleColor(2);

	ImGui::SetCursorScreenPos(ImVec2(pad, iy + 74 * s));
	if (g.native_ready && g.recomp_ready) {
		int v = g_native_mode ? 0 : 1;
		ImGui::PushStyleColor(ImGuiCol_Button, C::u(C::card));
		ImGui::PushStyleColor(ImGuiCol_ButtonHovered, C::u(C::card_hi));
		ImGui::PushStyleColor(ImGuiCol_Text, C::u(C::muted));
		if (ImGui::Button("Direkt##mode", ImVec2(110 * s, 34 * s))) v = 0;
		ImGui::SameLine(0, 6 * s);
		if (ImGui::Button("Rekompiliert##mode", ImVec2(165 * s, 34 * s))) v = 1;
		ImGui::PopStyleColor(3);
		g_native_mode = v == 0;
	}
	ImGui::SetCursorScreenPos(ImVec2(pad + W * 0.32f, iy + 68 * s));
	ImGui::PushStyleColor(ImGuiCol_Button, C::u(C::accent));
	ImGui::PushStyleColor(ImGuiCol_ButtonHovered, C::u(C::cyan));
	ImGui::PushStyleColor(ImGuiCol_Text, C::u(C::bottom));
	if (ImGui::Button("SPIEL STARTEN", ImVec2(230 * s, 46 * s))) request_launch(g);
	ImGui::PopStyleColor(3);
	ImGui::SameLine(0, 12 * s);
	ImGui::PushStyleColor(ImGuiCol_Button, C::u(C::card));
	ImGui::PushStyleColor(ImGuiCol_Text, C::u(C::muted));
	if (ImGui::Button("Beenden", ImVec2(120 * s, 46 * s))) g_want_exit = true;
	ImGui::PopStyleColor(2);

	// Fußzeile
	const char *hint = "Stick / Pfeile: Auswahl     A / Enter: Starten     M / Start: Modus     B / Esc: Beenden     Touch: antippen, nochmal antippen startet";
	text_fit(dl, ImVec2(pad, H - 34 * s), W - 220 * s, hint, C::u(C::muted), 13 * s);
	char fps[24]; snprintf(fps, sizeof fps, "%.0f fps", g_fps);
	float fw = ImGui::GetFont()->CalcTextSizeA(13 * s, FLT_MAX, 0, fps).x;
	dl->AddText(nullptr, 13 * s, ImVec2(W - pad - fw, H - 34 * s), C::u(C::muted), fps);
}

static SDL_GPUDevice *create_device() {
	SDL_PropertiesID p = SDL_CreateProperties();
	SDL_SetStringProperty(p, SDL_PROP_GPU_DEVICE_CREATE_NAME_STRING, "vulkan");
	SDL_SetBooleanProperty(p, SDL_PROP_GPU_DEVICE_CREATE_SHADERS_SPIRV_BOOLEAN, true);
	SDL_SetBooleanProperty(p, SDL_PROP_GPU_DEVICE_CREATE_FEATURE_CLIP_DISTANCE_BOOLEAN, false);   // G71 hat kein shaderClipDistance
	SDL_GPUDevice *d = SDL_CreateGPUDeviceWithProperties(p);
	if (!d) fprintf(stderr, "[dashboard] Vulkan: %s\n", SDL_GetError());
	SDL_DestroyProperties(p);
	return d;
}

int main(int argc, char **argv) {
	(void)argc; (void)argv;
	const char *home = getenv("HOME");
	if (!home) home = "/home/user";
	std::string root = getenv("VITA_GAMES") ? getenv("VITA_GAMES") : std::string(home) + "/vita/games";
	std::string mdir = getenv("VITA_MENU_DIR") ? getenv("VITA_MENU_DIR") : std::string(home) + "/vita/menu";
	g_req = mdir + "/.launch";
	g_font = exe_dir() + "/assets/NotoSans-Regular.ttf";

	if (!SDL_Init(SDL_INIT_VIDEO | SDL_INIT_GAMEPAD | SDL_INIT_EVENTS)) {
		fprintf(stderr, "[dashboard] SDL_Init: %s\n", SDL_GetError()); return 2;
	}
	SDL_Window *win = SDL_CreateWindow("PS Vita Dashboard", 960, 544, SDL_WINDOW_FULLSCREEN);
	if (!win) { fprintf(stderr, "[dashboard] Fenster: %s\n", SDL_GetError()); return 3; }
	g_dev = create_device();
	if (!g_dev) { SDL_DestroyWindow(win); SDL_Quit(); return 2; }
	if (!SDL_ClaimWindowForGPUDevice(g_dev, win)) {
		fprintf(stderr, "[dashboard] Swapchain: %s\n", SDL_GetError());
		SDL_DestroyGPUDevice(g_dev); SDL_DestroyWindow(win); SDL_Quit(); return 3;
	}

	IMGUI_CHECKVERSION();
	ImGui::CreateContext();
	ImGuiIO &io = ImGui::GetIO();
	io.IniFilename = nullptr;
	// Navigation wird in der SDL-Eventschleife gemacht: ImGui-Fokus blieb auf dem
	// Fullscreen-Fenster unzuverlässig und konnte Tasten ungewollt auf Buttons feuern.
	struct stat fs;
	if (stat(g_font.c_str(), &fs) == 0) io.Fonts->AddFontFromFileTTF(g_font.c_str(), 20.0f);
	else io.Fonts->AddFontDefaultVector();
	ImGui_ImplSDL3_InitForSDLGPU(win);
	ImGui_ImplSDLGPU3_InitInfo ii = {};
	ii.Device = g_dev;
	ii.ColorTargetFormat = SDL_GetGPUSwapchainTextureFormat(g_dev, win);
	ii.MSAASamples = SDL_GPU_SAMPLECOUNT_1;
	if (!ImGui_ImplSDLGPU3_Init(&ii)) {
		fprintf(stderr, "[dashboard] ImGui-GPU-Backend: %s\n", SDL_GetError());
		ImGui_ImplSDL3_Shutdown(); ImGui::DestroyContext();
		SDL_ReleaseWindowFromGPUDevice(g_dev, win); SDL_DestroyGPUDevice(g_dev); SDL_DestroyWindow(win); SDL_Quit(); return 2;
	}

	g_games = scan_games(root);
	if (!g_games.empty()) g_native_mode = g_games[0].native_ready;
	unsigned char blank[4] = {18, 30, 52, 255};
	g_blank = upload_rgba(blank, 1, 1);
	g_icons.resize(g_games.size(), g_blank);
	for (size_t i = 0; i < g_games.size(); i++)
		if (g_games[i].icon_px) g_icons[i] = upload_rgba(g_games[i].icon_px, g_games[i].icon_w, g_games[i].icon_h);
	free_icons(g_games);

	fprintf(stderr, "[dashboard] %zu Spiele aus %s\n", g_games.size(), root.c_str());
	while (!g_want_exit) {
		SDL_Event e;
		while (SDL_PollEvent(&e)) {
			ImGui_ImplSDL3_ProcessEvent(&e);
			if (e.type == SDL_EVENT_QUIT) g_want_exit = true;
			else if (e.type == SDL_EVENT_KEY_DOWN && !e.key.repeat) {
				switch (e.key.key) {
				case SDLK_ESCAPE: g_want_exit = true; break;
				case SDLK_LEFT: case SDLK_UP: select_delta(-1); break;
				case SDLK_RIGHT: case SDLK_DOWN: select_delta(1); break;
				case SDLK_RETURN: case SDLK_KP_ENTER:
					if (!g_games.empty()) request_launch(g_games[g_sel]);
					break;
				case SDLK_M: toggle_mode(); break;
				default: break;
				}
			} else if (e.type == SDL_EVENT_GAMEPAD_BUTTON_DOWN) {
				switch (e.gbutton.button) {
				case SDL_GAMEPAD_BUTTON_DPAD_LEFT: case SDL_GAMEPAD_BUTTON_DPAD_UP: select_delta(-1); break;
				case SDL_GAMEPAD_BUTTON_DPAD_RIGHT: case SDL_GAMEPAD_BUTTON_DPAD_DOWN: select_delta(1); break;
				case SDL_GAMEPAD_BUTTON_SOUTH:
					if (!g_games.empty()) request_launch(g_games[g_sel]);
					break;
				case SDL_GAMEPAD_BUTTON_START: toggle_mode(); break;
				case SDL_GAMEPAD_BUTTON_EAST: case SDL_GAMEPAD_BUTTON_BACK: case SDL_GAMEPAD_BUTTON_GUIDE:
					g_want_exit = true;
					break;
				default: break;
				}
			} else if (e.type == SDL_EVENT_GAMEPAD_AXIS_MOTION && g_axis_cooldown <= 0) {
				if (e.gaxis.axis == SDL_GAMEPAD_AXIS_LEFTX || e.gaxis.axis == SDL_GAMEPAD_AXIS_RIGHTX) {
					if (e.gaxis.value > 16000) { select_delta(1); g_axis_cooldown = 0.25f; }
					else if (e.gaxis.value < -16000) { select_delta(-1); g_axis_cooldown = 0.25f; }
				}
			} else if (e.type == SDL_EVENT_MOUSE_BUTTON_DOWN && e.button.button == SDL_BUTTON_LEFT) {
				// SDL erzeugt aus Touch zusätzlich Mausereignisse; nur die zählen,
				// sonst würde ein Tap zweimal ausgewertet.
				tap_at((float)e.button.x, (float)e.button.y);
			}
		}
		ImGui_ImplSDLGPU3_NewFrame();
		ImGui_ImplSDL3_NewFrame();
		ImGui::NewFrame();
		ImGui::SetNextWindowPos(ImVec2(0, 0));
		ImGui::SetNextWindowSize(io.DisplaySize);
		ImGui::Begin("##dashboard", nullptr, ImGuiWindowFlags_NoDecoration | ImGuiWindowFlags_NoResize |
		             ImGuiWindowFlags_NoMove | ImGuiWindowFlags_NoScrollbar | ImGuiWindowFlags_NoSavedSettings |
		             ImGuiWindowFlags_NoBackground);
		build_ui();
		ImGui::End();
		ImGui::Render();

		ImDrawData *dd = ImGui::GetDrawData();
		SDL_GPUCommandBuffer *cb = SDL_AcquireGPUCommandBuffer(g_dev);
		if (cb) {
			SDL_GPUTexture *sc = nullptr; Uint32 sw = 0, sh = 0;
			SDL_WaitAndAcquireGPUSwapchainTexture(cb, win, &sc, &sw, &sh);
			if (sc) {
				if (dd && dd->TotalVtxCount) ImGui_ImplSDLGPU3_PrepareDrawData(dd, cb);
				SDL_GPUColorTargetInfo ti = {};
				ti.texture = sc;
				ti.load_op = SDL_GPU_LOADOP_CLEAR;
				ti.store_op = SDL_GPU_STOREOP_STORE;
				SDL_GPURenderPass *rp = SDL_BeginGPURenderPass(cb, &ti, 1, nullptr);
				if (dd && dd->TotalVtxCount) ImGui_ImplSDLGPU3_RenderDrawData(dd, cb, rp);
				SDL_EndGPURenderPass(rp);
			}
			SDL_SubmitGPUCommandBuffer(cb);
		}
		if (io.DeltaTime > 0) {
			g_fps = g_fps * 0.92f + (1.0f / io.DeltaTime) * 0.08f;
			if (g_axis_cooldown > 0) g_axis_cooldown -= io.DeltaTime;
		}
	}

	for (SDL_GPUTexture *t : g_icons) if (t && t != g_blank) SDL_ReleaseGPUTexture(g_dev, t);
	if (g_blank) SDL_ReleaseGPUTexture(g_dev, g_blank);
	ImGui_ImplSDLGPU3_Shutdown();
	ImGui_ImplSDL3_Shutdown();
	ImGui::DestroyContext();
	SDL_ReleaseWindowFromGPUDevice(g_dev, win);
	SDL_DestroyGPUDevice(g_dev);
	SDL_DestroyWindow(win);
	SDL_Quit();
	return 0;
}
