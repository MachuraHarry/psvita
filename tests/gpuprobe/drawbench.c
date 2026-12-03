/* drawbench: Kosten je Draw auf PanVK/Mali-G71, je nachdem was zwischen den Draws neu gebunden wird.
 * Ein Renderziel 640x368, pro Bild N winzige Dreiecke (Pixelarbeit vernachlässigbar), ohne Fenster.
 *   drawbench <modus> [draws=1000] [sekunden=6]
 *   modus 0: nichts neu binden (Uniforms und Textur einmal vor der Schleife)
 *   modus 1: Vertex- und Fragment-Uniforms vor jedem Draw neu (SDL_PushGPU*UniformData), so wie die Runtime
 *   modus 2: nur die Textur vor jedem Draw neu binden (zwei Texturen im Wechsel)
 *   modus 3: nur Vertex-Uniforms je Draw      modus 4: nur Fragment-Uniforms je Draw
 *   modus 5: indizierte Draws, nichts neu binden; 4. Argument = Größe des gebundenen Indexpuffers in Bytes (16 Bit)
 *   modus 6: wie 5, dazu Uniforms je Draw (das Muster der Runtime)
 *   DB_HINT=1: first_instance = 3 als Indexbereich (lokaler Treiberpatch, PANVK_INDEX_RANGE_HINT=1)
 * Ausgabe: ms je Bild (Einreichen bis Fence fertig) und µs je Draw. Die Jobzahlen liefert tests/mperf daneben. */
#include <SDL3/SDL.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static void *slurp(const char *p, size_t *n) { FILE *f = fopen(p, "rb"); if (!f) return 0; fseek(f, 0, SEEK_END); long l = ftell(f); fseek(f, 0, SEEK_SET); void *b = malloc(l); *n = fread(b, 1, l, f); fclose(f); return b; }
int main(int argc, char **argv) {
	int mode = argc > 1 ? atoi(argv[1]) : 0, N = argc > 2 ? atoi(argv[2]) : 1000; double secs = argc > 3 ? atof(argv[3]) : 6; uint32_t ibytes = argc > 4 ? (uint32_t)atoi(argv[4]) : 65536;
	if (!SDL_Init(SDL_INIT_VIDEO)) { printf("SDL_Init: %s\n", SDL_GetError()); return 3; }
	uint32_t vk10[55] = {0}; vk10[0] = 1; vk10[26] = 1;
	SDL_GPUVulkanOptions vo = {0}; vo.vulkan_api_version = 1u << 22; vo.vulkan_10_physical_device_features = vk10;
	SDL_PropertiesID p = SDL_CreateProperties();
	SDL_SetBooleanProperty(p, SDL_PROP_GPU_DEVICE_CREATE_SHADERS_SPIRV_BOOLEAN, true);
	SDL_SetStringProperty(p, SDL_PROP_GPU_DEVICE_CREATE_NAME_STRING, "vulkan");
	SDL_SetPointerProperty(p, SDL_PROP_GPU_DEVICE_CREATE_VULKAN_OPTIONS_POINTER, &vo);
	SDL_SetBooleanProperty(p, SDL_PROP_GPU_DEVICE_CREATE_FEATURE_CLIP_DISTANCE_BOOLEAN, false);
	SDL_GPUDevice *d = SDL_CreateGPUDeviceWithProperties(p);
	if (!d) { printf("kein Device: %s\n", SDL_GetError()); return 2; }
	size_t n; void *b;
	SDL_GPUShaderCreateInfo si = {0}; si.entrypoint = "main"; si.format = SDL_GPU_SHADERFORMAT_SPIRV;
	b = slurp("db.vert.spv", &n); if (!b) return 4; si.code = b; si.code_size = n; si.stage = SDL_GPU_SHADERSTAGE_VERTEX; si.num_uniform_buffers = 1; si.num_samplers = 0;
	SDL_GPUShader *sv = SDL_CreateGPUShader(d, &si);
	b = slurp("db.frag.spv", &n); if (!b) return 4; si.code = b; si.code_size = n; si.stage = SDL_GPU_SHADERSTAGE_FRAGMENT; si.num_uniform_buffers = 1; si.num_samplers = 1;
	SDL_GPUShader *sf = SDL_CreateGPUShader(d, &si);
	if (!sv || !sf) { printf("Shader: %s\n", SDL_GetError()); return 4; }
	SDL_GPUTextureCreateInfo ti = {0}; ti.type = SDL_GPU_TEXTURETYPE_2D; ti.format = SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM; ti.width = 640; ti.height = 368; ti.layer_count_or_depth = 1; ti.num_levels = 1;
	ti.usage = SDL_GPU_TEXTUREUSAGE_COLOR_TARGET;
	SDL_GPUTexture *rt = SDL_CreateGPUTexture(d, &ti);
	ti.width = ti.height = 16; ti.usage = SDL_GPU_TEXTUREUSAGE_SAMPLER;
	SDL_GPUTexture *tx[2] = { SDL_CreateGPUTexture(d, &ti), SDL_CreateGPUTexture(d, &ti) };
	SDL_GPUSamplerCreateInfo sci = {0}; SDL_GPUSampler *smp = SDL_CreateGPUSampler(d, &sci);
	SDL_GPUGraphicsPipelineCreateInfo pi = {0}; pi.vertex_shader = sv; pi.fragment_shader = sf; pi.primitive_type = SDL_GPU_PRIMITIVETYPE_TRIANGLELIST;
	SDL_GPUColorTargetDescription cd = {0}; cd.format = SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;
	pi.target_info.num_color_targets = 1; pi.target_info.color_target_descriptions = &cd;
	SDL_GPUGraphicsPipeline *pl = SDL_CreateGPUGraphicsPipeline(d, &pi);
	if (!pl || !rt || !tx[0] || !tx[1] || !smp) { printf("Aufbau: %s\n", SDL_GetError()); return 4; }
	SDL_GPUBuffer *ib = 0;
	if (mode >= 5) {
		SDL_GPUBufferCreateInfo bi = { .usage = SDL_GPU_BUFFERUSAGE_INDEX, .size = ibytes }; ib = SDL_CreateGPUBuffer(d, &bi);
		SDL_GPUTransferBufferCreateInfo xi = { .usage = SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD, .size = 4096 }; SDL_GPUTransferBuffer *xf = SDL_CreateGPUTransferBuffer(d, &xi);
		uint16_t *m = SDL_MapGPUTransferBuffer(d, xf, false); for (int i = 0; i < 2048; i++) m[i] = (uint16_t)(i % 3); SDL_UnmapGPUTransferBuffer(d, xf);
		SDL_GPUCommandBuffer *cb = SDL_AcquireGPUCommandBuffer(d); SDL_GPUCopyPass *cp = SDL_BeginGPUCopyPass(cb);
		SDL_GPUTransferBufferLocation s = { .transfer_buffer = xf }; SDL_GPUBufferRegion r = { .buffer = ib, .size = 4096 }; SDL_UploadToGPUBuffer(cp, &s, &r, false);
		SDL_EndGPUCopyPass(cp); SDL_SubmitGPUCommandBuffer(cb);
	}
	Uint64 t0 = SDL_GetTicksNS(), busy = 0, cpu = 0; int frames = 0;
	while ((SDL_GetTicksNS() - t0) / 1e9 < secs) {
		Uint64 a = SDL_GetTicksNS();
		SDL_GPUCommandBuffer *cb = SDL_AcquireGPUCommandBuffer(d);
		SDL_GPUColorTargetInfo ct = {0}; ct.texture = rt; ct.load_op = SDL_GPU_LOADOP_CLEAR; ct.store_op = SDL_GPU_STOREOP_STORE;
		SDL_GPURenderPass *rp = SDL_BeginGPURenderPass(cb, &ct, 1, 0);
		SDL_BindGPUGraphicsPipeline(rp, pl);
		float off[4] = {0, 0, 0, 0}, col[4] = {1, 1, 1, 1};
		SDL_GPUTextureSamplerBinding sb = { tx[0], smp };
		SDL_BindGPUFragmentSamplers(rp, 0, &sb, 1);
		SDL_PushGPUVertexUniformData(cb, 0, off, sizeof off);
		SDL_PushGPUFragmentUniformData(cb, 0, col, sizeof col);
		if (ib) { SDL_GPUBufferBinding bb = { .buffer = ib }; SDL_BindGPUIndexBuffer(rp, &bb, SDL_GPU_INDEXELEMENTSIZE_16BIT); }
		for (int i = 0; i < N; i++) {
			if (mode == 1 || mode == 3 || mode == 6) { off[0] = (i % 40) / 20.f - 0.98f; off[1] = (i / 40 % 40) / 20.f - 0.98f; SDL_PushGPUVertexUniformData(cb, 0, off, sizeof off); }
			if (mode == 1 || mode == 4 || mode == 6) { col[0] = (i & 7) / 7.f; SDL_PushGPUFragmentUniformData(cb, 0, col, sizeof col); }
			if (mode == 2) { sb.texture = tx[i & 1]; SDL_BindGPUFragmentSamplers(rp, 0, &sb, 1); }
			if (ib) SDL_DrawGPUIndexedPrimitives(rp, 3, 1, (i % 600) * 3, 0, getenv("DB_HINT") ? 3 : 0); else SDL_DrawGPUPrimitives(rp, 3, 1, 0, 0);
		}
		SDL_EndGPURenderPass(rp);
		Uint64 s = SDL_GetTicksNS();
		SDL_GPUFence *f = SDL_SubmitGPUCommandBufferAndAcquireFence(cb);
		SDL_WaitForGPUFences(d, true, &f, 1); SDL_ReleaseGPUFence(d, f);
		Uint64 e = SDL_GetTicksNS(); cpu += s - a; busy += e - s; frames++;
	}
	printf("modus %d, %d Draws: %d Bilder, Aufzeichnen %.2f ms, Einreichen bis fertig %.2f ms je Bild = %.1f us je Draw\n", mode, N, frames, cpu / 1e6 / frames, busy / 1e6 / frames, busy / 1e3 / frames / N);
	return 0;
}
