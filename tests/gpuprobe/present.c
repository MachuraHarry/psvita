/* present: kann die Queue des Vulkan-Geräts auf das X11-Display präsentieren? (SDL prüft das per SDL_Vulkan_GetPresentationSupport) */
#include <SDL3/SDL.h>
#include <SDL3/SDL_vulkan.h>
#include <vulkan/vulkan.h>
#include <stdio.h>
int main(void) {
	if (!SDL_Init(SDL_INIT_VIDEO) || !SDL_Vulkan_LoadLibrary(NULL)) { printf("SDL: %s\n", SDL_GetError()); return 1; }
	Uint32 ne; const char *const *ext = SDL_Vulkan_GetInstanceExtensions(&ne);
	for (Uint32 i = 0; i < ne; i++) printf("Instanz-Extension für SDL: %s\n", ext[i]);
	VkInstanceCreateInfo ci = {VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO}; ci.enabledExtensionCount = ne; ci.ppEnabledExtensionNames = ext;
	VkInstance inst; VkResult r = vkCreateInstance(&ci, 0, &inst); printf("vkCreateInstance: %d\n", r); if (r) return 2;
	uint32_t n = 1; VkPhysicalDevice pd; vkEnumeratePhysicalDevices(inst, &n, &pd); if (!n) { printf("kein Gerät\n"); return 3; }
	printf("Präsentation auf Queue 0: %s\n", SDL_Vulkan_GetPresentationSupport(inst, pd, 0) ? "ja" : "NEIN");
	if (SDL_GetError()[0]) printf("SDL-Fehler: %s\n", SDL_GetError());
	return 0;
}
