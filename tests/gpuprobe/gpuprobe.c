/* gpuprobe: Phase-1-Abnahmetest. Erzeugt ein SDL3-GPU-Device so wie Nativ (runtime/gfx/gfx_gpu.c,
 * gfx_gpu_create_device), meldet Treiber und Formate und zeichnet einige Sekunden lang ein Dreieck.
 * Aufruf: ./gpuprobe [sekunden]   (Shader tri.vert.spv / tri.frag.spv im aktuellen Verzeichnis)
 * Exit: 0 = gezeichnet, 2 = kein Device, 3 = Fenster/Swapchain, 4 = Shader/Pipeline */
#include <SDL3/SDL.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void *slurp(const char *p, size_t *n) {
	FILE *f = fopen(p, "rb"); if (!f) return 0;
	fseek(f, 0, SEEK_END); long l = ftell(f); fseek(f, 0, SEEK_SET);
	void *b = malloc(l); *n = fread(b, 1, l, f); fclose(f); return b;
}

static SDL_GPUDevice *create_like_nativ(int *with_extras) {
	/* genau wie Nativ: VK 1.0, dazu robustBufferAccess [0] und fragmentStoresAndAtomics [26] */
	uint32_t vk10[55] = {0}; vk10[0] = 1; vk10[26] = 1;
	SDL_GPUVulkanOptions vo = {0}; vo.vulkan_api_version = 1u << 22; vo.vulkan_10_physical_device_features = vk10;
	SDL_PropertiesID p = SDL_CreateProperties();
	SDL_SetBooleanProperty(p, SDL_PROP_GPU_DEVICE_CREATE_SHADERS_SPIRV_BOOLEAN, true);
	SDL_SetBooleanProperty(p, SDL_PROP_GPU_DEVICE_CREATE_DEBUGMODE_BOOLEAN, getenv("PROBE_DEBUG") != 0);
	SDL_SetStringProperty(p, SDL_PROP_GPU_DEVICE_CREATE_NAME_STRING, "vulkan");
	SDL_SetPointerProperty(p, SDL_PROP_GPU_DEVICE_CREATE_VULKAN_OPTIONS_POINTER, &vo);
	/* PROBE_NOCLIP=1: shaderClipDistance abwählen (Mali-G71/PanVK v6 hat es nicht, SDL verlangt es sonst) */
	if (getenv("PROBE_NOCLIP")) SDL_SetBooleanProperty(p, SDL_PROP_GPU_DEVICE_CREATE_FEATURE_CLIP_DISTANCE_BOOLEAN, false);
	SDL_GPUDevice *d = SDL_CreateGPUDeviceWithProperties(p);
	SDL_DestroyProperties(p);
	*with_extras = d != 0;
	if (!d) {
		printf("[probe] mit robustBufferAccess+fragmentStoresAndAtomics: FEHLGESCHLAGEN (%s)\n", SDL_GetError());
		/* Nativs Fallback (ohne die Extras), hier mit denselben Abwahlen */
		SDL_PropertiesID q = SDL_CreateProperties();
		SDL_SetBooleanProperty(q, SDL_PROP_GPU_DEVICE_CREATE_SHADERS_SPIRV_BOOLEAN, true);
		SDL_SetStringProperty(q, SDL_PROP_GPU_DEVICE_CREATE_NAME_STRING, "vulkan");
		if (getenv("PROBE_NOCLIP")) SDL_SetBooleanProperty(q, SDL_PROP_GPU_DEVICE_CREATE_FEATURE_CLIP_DISTANCE_BOOLEAN, false);
		d = SDL_CreateGPUDeviceWithProperties(q); SDL_DestroyProperties(q);
	}
	return d;
}

int main(int argc, char **argv) {
	float secs = argc > 1 ? (float)atof(argv[1]) : 5.f;
	if (!SDL_Init(SDL_INIT_VIDEO)) { printf("[probe] SDL_Init: %s\n", SDL_GetError()); return 3; }
	printf("[probe] SDL %d.%d.%d, Video: %s\n", SDL_MAJOR_VERSION, SDL_MINOR_VERSION, SDL_MICRO_VERSION, SDL_GetCurrentVideoDriver());
	int extras;
	SDL_GPUDevice *d = create_like_nativ(&extras);
	if (!d) { printf("[probe] KEIN GPU-DEVICE: %s\n", SDL_GetError()); return 2; }
	SDL_PropertiesID dp = SDL_GetGPUDeviceProperties(d);
	printf("[probe] Device OK: Backend=%s Name=%s Treiber=%s %s, Nativ-Extras=%s\n", SDL_GetGPUDeviceDriver(d),
	       SDL_GetStringProperty(dp, SDL_PROP_GPU_DEVICE_NAME_STRING, "?"),
	       SDL_GetStringProperty(dp, SDL_PROP_GPU_DEVICE_DRIVER_NAME_STRING, "?"),
	       SDL_GetStringProperty(dp, SDL_PROP_GPU_DEVICE_DRIVER_VERSION_STRING, "?"), extras ? "ja" : "nein");

	static const struct { SDL_GPUTextureFormat f; const char *n; SDL_GPUTextureUsageFlags u; } fm[] = {
		{SDL_GPU_TEXTUREFORMAT_D24_UNORM_S8_UINT, "D24_UNORM_S8_UINT (Tiefe)", SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET},
		{SDL_GPU_TEXTUREFORMAT_D32_FLOAT_S8_UINT, "D32_FLOAT_S8_UINT (Tiefe)", SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET},
		{SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM, "RGBA8 (RT)", SDL_GPU_TEXTUREUSAGE_COLOR_TARGET},
		{SDL_GPU_TEXTUREFORMAT_R16G16B16A16_FLOAT, "RGBA16F (RT)", SDL_GPU_TEXTUREUSAGE_COLOR_TARGET},
		{SDL_GPU_TEXTUREFORMAT_R32G32B32A32_FLOAT, "RGBA32F (RT)", SDL_GPU_TEXTUREUSAGE_COLOR_TARGET},
		{SDL_GPU_TEXTUREFORMAT_R11G11B10_UFLOAT, "R11G11B10F (RT)", SDL_GPU_TEXTUREUSAGE_COLOR_TARGET},
		{SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM_SRGB, "RGBA8 sRGB (Sampler)", SDL_GPU_TEXTUREUSAGE_SAMPLER},
		{SDL_GPU_TEXTUREFORMAT_BC1_RGBA_UNORM, "BC1 (Sampler)", SDL_GPU_TEXTUREUSAGE_SAMPLER},
		{SDL_GPU_TEXTUREFORMAT_BC2_RGBA_UNORM, "BC2 (Sampler)", SDL_GPU_TEXTUREUSAGE_SAMPLER},
		{SDL_GPU_TEXTUREFORMAT_BC3_RGBA_UNORM, "BC3 (Sampler)", SDL_GPU_TEXTUREUSAGE_SAMPLER},
		{SDL_GPU_TEXTUREFORMAT_BC4_R_UNORM, "BC4 (Sampler)", SDL_GPU_TEXTUREUSAGE_SAMPLER},
	};
	for (size_t i = 0; i < SDL_arraysize(fm); i++)
		printf("[probe] Format %-28s %s\n", fm[i].n, SDL_GPUTextureSupportsFormat(d, fm[i].f, SDL_GPU_TEXTURETYPE_2D, fm[i].u) ? "ja" : "NEIN");

	int ww = getenv("PROBE_W") ? atoi(getenv("PROBE_W")) : 960, wh = getenv("PROBE_H") ? atoi(getenv("PROBE_H")) : 544;
	SDL_Window *w = SDL_CreateWindow("gpuprobe", ww, wh, SDL_WINDOW_RESIZABLE | (getenv("PROBE_FULLSCREEN") ? SDL_WINDOW_FULLSCREEN : 0));
	if (!w || !SDL_ClaimWindowForGPUDevice(d, w)) { printf("[probe] Fenster/Swapchain: %s\n", SDL_GetError()); return 3; }

	size_t vn, fn; void *vs = slurp("tri.vert.spv", &vn), *fs = slurp("tri.frag.spv", &fn);
	if (!vs || !fs) { printf("[probe] tri.*.spv nicht gefunden\n"); return 4; }
	SDL_GPUShaderCreateInfo si = {0};
	si.code = vs; si.code_size = vn; si.entrypoint = "main"; si.format = SDL_GPU_SHADERFORMAT_SPIRV; si.stage = SDL_GPU_SHADERSTAGE_VERTEX;
	SDL_GPUShader *sv = SDL_CreateGPUShader(d, &si);
	si.code = fs; si.code_size = fn; si.stage = SDL_GPU_SHADERSTAGE_FRAGMENT;
	SDL_GPUShader *sf = SDL_CreateGPUShader(d, &si);
	if (!sv || !sf) { printf("[probe] Shader: %s\n", SDL_GetError()); return 4; }
	if (getenv("PROBE_PRESENT")) {   /* PROBE_PRESENT=vsync|mailbox|immediate */
		const char *m = getenv("PROBE_PRESENT");
		SDL_GPUPresentMode pm = !strcmp(m, "mailbox") ? SDL_GPU_PRESENTMODE_MAILBOX : !strcmp(m, "immediate") ? SDL_GPU_PRESENTMODE_IMMEDIATE : SDL_GPU_PRESENTMODE_VSYNC;
		printf("[probe] Present-Modus %s: %s\n", m, SDL_SetGPUSwapchainParameters(d, w, SDL_GPU_SWAPCHAINCOMPOSITION_SDR, pm) ? "ok" : SDL_GetError());
	}
	SDL_GPUColorTargetDescription ct = {0}; ct.format = SDL_GetGPUSwapchainTextureFormat(d, w);
	SDL_GPUGraphicsPipelineCreateInfo pi = {0};
	pi.vertex_shader = sv; pi.fragment_shader = sf; pi.primitive_type = SDL_GPU_PRIMITIVETYPE_TRIANGLELIST;
	pi.target_info.num_color_targets = 1; pi.target_info.color_target_descriptions = &ct;
	SDL_GPUGraphicsPipeline *pl = SDL_CreateGPUGraphicsPipeline(d, &pi);
	if (!pl) { printf("[probe] Pipeline: %s\n", SDL_GetError()); return 4; }

	Uint64 t0 = SDL_GetTicks(), frames = 0; int ok = 0;
	for (int run = 1; run && SDL_GetTicks() - t0 < (Uint64)(secs * 1000);) {
		SDL_Event e; while (SDL_PollEvent(&e)) if (e.type == SDL_EVENT_QUIT || e.type == SDL_EVENT_KEY_DOWN) run = 0;
		SDL_GPUCommandBuffer *cb = SDL_AcquireGPUCommandBuffer(d);
		SDL_GPUTexture *sc; Uint32 sw, sh;
		if (!SDL_WaitAndAcquireGPUSwapchainTexture(cb, w, &sc, &sw, &sh)) { printf("[probe] Swapchain-Acquire: %s\n", SDL_GetError()); return 3; }
		if (sc) {
			float g = (float)((SDL_GetTicks() - t0) % 2000) / 2000.f;
			SDL_GPUColorTargetInfo ti = {0}; ti.texture = sc; ti.load_op = SDL_GPU_LOADOP_CLEAR; ti.store_op = SDL_GPU_STOREOP_STORE;
			ti.clear_color = (SDL_FColor){0.1f, 0.1f * g, 0.2f, 1.f};
			SDL_GPURenderPass *rp = SDL_BeginGPURenderPass(cb, &ti, 1, 0);
			SDL_BindGPUGraphicsPipeline(rp, pl); SDL_DrawGPUPrimitives(rp, 3, 1, 0, 0);
			SDL_EndGPURenderPass(rp); frames++; ok = 1;
		}
		SDL_SubmitGPUCommandBuffer(cb);
	}
	float el = (SDL_GetTicks() - t0) / 1000.f;
	printf("[probe] %llu Frames in %.1f s (%.1f fps) -> %s\n", (unsigned long long)frames, el, frames / el, ok ? "DREIECK GEZEICHNET" : "nichts gezeichnet");
	SDL_ReleaseGPUGraphicsPipeline(d, pl); SDL_ReleaseGPUShader(d, sv); SDL_ReleaseGPUShader(d, sf);
	SDL_ReleaseWindowFromGPUDevice(d, w); SDL_DestroyWindow(w); SDL_DestroyGPUDevice(d); SDL_Quit();
	return ok ? 0 : 3;
}
