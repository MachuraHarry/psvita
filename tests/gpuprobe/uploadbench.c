/* uploadbench: was kostet SDL_UploadToGPUBuffer auf PanVK/Mali-G71? PanVK kopiert Puffer mit einem Compute-Shader,
 * ein Aufruf je Block; die Blockgröße ist min(16, Ausrichtung von Offsets und Größe) Bytes (vk_meta_copy_fill_update.c).
 *   uploadbench <bytes> <ausrichtung 1|2|4|8|16> [sekunden=5]
 * Pro Bild ein Copy-Pass mit einem Upload von <bytes> ab Offset <ausrichtung> (Größe auf die Ausrichtung gerundet,
 * bei 1 ungerade). Ausgabe: ms je Bild (Einreichen bis Fence fertig) und ns je Byte. */
#include <SDL3/SDL.h>
#include <stdio.h>
#include <stdlib.h>
int main(int argc, char **argv) {
	uint32_t bytes = argc > 1 ? (uint32_t)atoi(argv[1]) : 1 << 20, al = argc > 2 ? (uint32_t)atoi(argv[2]) : 16; double secs = argc > 3 ? atof(argv[3]) : 5;
	if (!SDL_Init(SDL_INIT_VIDEO)) return 3;
	uint32_t vk10[55] = {0}; vk10[0] = 1; vk10[26] = 1;
	SDL_GPUVulkanOptions vo = {0}; vo.vulkan_api_version = 1u << 22; vo.vulkan_10_physical_device_features = vk10;
	SDL_PropertiesID p = SDL_CreateProperties();
	SDL_SetBooleanProperty(p, SDL_PROP_GPU_DEVICE_CREATE_SHADERS_SPIRV_BOOLEAN, true);
	SDL_SetStringProperty(p, SDL_PROP_GPU_DEVICE_CREATE_NAME_STRING, "vulkan");
	SDL_SetPointerProperty(p, SDL_PROP_GPU_DEVICE_CREATE_VULKAN_OPTIONS_POINTER, &vo);
	SDL_SetBooleanProperty(p, SDL_PROP_GPU_DEVICE_CREATE_FEATURE_CLIP_DISTANCE_BOOLEAN, false);
	SDL_GPUDevice *d = SDL_CreateGPUDeviceWithProperties(p);
	if (!d) { printf("kein Device: %s\n", SDL_GetError()); return 2; }
	uint32_t size = bytes / al * al; if (al == 1) size |= 1;
	SDL_GPUBufferCreateInfo bi = { .usage = SDL_GPU_BUFFERUSAGE_GRAPHICS_STORAGE_READ, .size = size + 64 };
	SDL_GPUBuffer *buf = SDL_CreateGPUBuffer(d, &bi);
	SDL_GPUTransferBufferCreateInfo xi = { .usage = SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD, .size = size + 64 };
	SDL_GPUTransferBuffer *xf = SDL_CreateGPUTransferBuffer(d, &xi);
	if (!buf || !xf) { printf("Puffer: %s\n", SDL_GetError()); return 4; }
	Uint64 t0 = SDL_GetTicksNS(), busy = 0; int frames = 0;
	while ((SDL_GetTicksNS() - t0) / 1e9 < secs) {
		SDL_GPUCommandBuffer *cb = SDL_AcquireGPUCommandBuffer(d);
		SDL_GPUCopyPass *cp = SDL_BeginGPUCopyPass(cb);
		SDL_GPUTransferBufferLocation s = { .transfer_buffer = xf, .offset = al }; SDL_GPUBufferRegion r = { .buffer = buf, .offset = al, .size = size };
		SDL_UploadToGPUBuffer(cp, &s, &r, false);
		SDL_EndGPUCopyPass(cp);
		Uint64 a = SDL_GetTicksNS();
		SDL_GPUFence *f = SDL_SubmitGPUCommandBufferAndAcquireFence(cb);
		SDL_WaitForGPUFences(d, true, &f, 1); SDL_ReleaseGPUFence(d, f);
		busy += SDL_GetTicksNS() - a; frames++;
	}
	printf("%u Bytes, Ausrichtung %u: %d Bilder, %.2f ms je Upload = %.1f ns je Byte\n", size, al, frames, busy / 1e6 / frames, (double)busy / frames / size);
	return 0;
}
