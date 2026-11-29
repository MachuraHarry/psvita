/* vkfeat: was meldet der Vulkan-Treiber? Gezielt die Punkte, an denen SDL3-GPU und Nativ ein Gerät annehmen oder
 * ablehnen (SDL 3.4.16 SDL_gpu_vulkan.c: IsDeviceSuitable/CheckDeviceExtensions; Nativ gfx_gpu.c). */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <vulkan/vulkan.h>

#define F(x) {#x, offsetof(VkPhysicalDeviceFeatures, x)}
static const struct { const char *n; size_t off; const char *who; } feats[] = {
	{"independentBlend", offsetof(VkPhysicalDeviceFeatures, independentBlend), "SDL Pflicht"},
	{"sampleRateShading", offsetof(VkPhysicalDeviceFeatures, sampleRateShading), "SDL Pflicht"},
	{"imageCubeArray", offsetof(VkPhysicalDeviceFeatures, imageCubeArray), "SDL Pflicht"},
	{"samplerAnisotropy", offsetof(VkPhysicalDeviceFeatures, samplerAnisotropy), "SDL (abschaltbar)"},
	{"depthClamp", offsetof(VkPhysicalDeviceFeatures, depthClamp), "SDL (abschaltbar)"},
	{"shaderClipDistance", offsetof(VkPhysicalDeviceFeatures, shaderClipDistance), "SDL (abschaltbar)"},
	{"drawIndirectFirstInstance", offsetof(VkPhysicalDeviceFeatures, drawIndirectFirstInstance), "SDL (abschaltbar)"},
	{"robustBufferAccess", offsetof(VkPhysicalDeviceFeatures, robustBufferAccess), "Nativ (optional)"},
	{"fragmentStoresAndAtomics", offsetof(VkPhysicalDeviceFeatures, fragmentStoresAndAtomics), "Nativ (optional)"},
	{"fillModeNonSolid", offsetof(VkPhysicalDeviceFeatures, fillModeNonSolid), "SDL (optional)"},
	{"multiDrawIndirect", offsetof(VkPhysicalDeviceFeatures, multiDrawIndirect), "SDL (optional)"},
	{"textureCompressionBC", offsetof(VkPhysicalDeviceFeatures, textureCompressionBC), "Nativ (Fallback da)"},
	{"textureCompressionETC2", offsetof(VkPhysicalDeviceFeatures, textureCompressionETC2), "Info"},
	{"textureCompressionASTC_LDR", offsetof(VkPhysicalDeviceFeatures, textureCompressionASTC_LDR), "Info"},
	{"geometryShader", offsetof(VkPhysicalDeviceFeatures, geometryShader), "Info"},
};

int main(void) {
	VkApplicationInfo ai = {VK_STRUCTURE_TYPE_APPLICATION_INFO}; ai.apiVersion = VK_API_VERSION_1_0;
	VkInstanceCreateInfo ci = {VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO}; ci.pApplicationInfo = &ai;
	VkInstance inst; VkResult r = vkCreateInstance(&ci, 0, &inst);
	if (r) { printf("vkCreateInstance: %d\n", r); return 1; }
	uint32_t n = 0; vkEnumeratePhysicalDevices(inst, &n, 0);
	printf("Physische Geräte: %u\n", n);
	if (!n) return 2;
	VkPhysicalDevice pd[8]; if (n > 8) n = 8; vkEnumeratePhysicalDevices(inst, &n, pd);
	for (uint32_t i = 0; i < n; i++) {
		VkPhysicalDeviceProperties p; vkGetPhysicalDeviceProperties(pd[i], &p);
		printf("\n== %s  Vulkan %u.%u.%u  Treiber 0x%x  Typ %d\n", p.deviceName, VK_API_VERSION_MAJOR(p.apiVersion),
		       VK_API_VERSION_MINOR(p.apiVersion), VK_API_VERSION_PATCH(p.apiVersion), p.driverVersion, p.deviceType);
		VkPhysicalDeviceFeatures f; vkGetPhysicalDeviceFeatures(pd[i], &f);
		for (size_t k = 0; k < sizeof feats / sizeof *feats; k++)
			printf("  %-28s %-4s  [%s]\n", feats[k].n, *(VkBool32 *)((char *)&f + feats[k].off) ? "ja" : "NEIN", feats[k].who);
		uint32_t ne = 0; vkEnumerateDeviceExtensionProperties(pd[i], 0, &ne, 0);
		VkExtensionProperties *e = calloc(ne, sizeof *e); vkEnumerateDeviceExtensionProperties(pd[i], 0, &ne, e);
		const char *want[] = {"VK_KHR_swapchain", "VK_KHR_maintenance1", "VK_KHR_driver_properties"};
		for (int w = 0; w < 3; w++) { int have = 0; for (uint32_t j = 0; j < ne; j++) if (!strcmp(e[j].extensionName, want[w])) have = 1;
			printf("  %-28s %-4s  [%s]\n", want[w], have ? "ja" : "NEIN", w < 2 ? "SDL Pflicht" : "SDL optional"); }
		printf("  (%u Device-Extensions gesamt)\n", ne);
		static const struct { VkFormat f; const char *n; VkFormatFeatureFlags need; } fm[] = {
			{VK_FORMAT_D24_UNORM_S8_UINT, "D24S8 depth", VK_FORMAT_FEATURE_DEPTH_STENCIL_ATTACHMENT_BIT},
			{VK_FORMAT_D32_SFLOAT_S8_UINT, "D32S8 depth", VK_FORMAT_FEATURE_DEPTH_STENCIL_ATTACHMENT_BIT},
			{VK_FORMAT_B10G11R11_UFLOAT_PACK32, "R11G11B10F RT", VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT},
			{VK_FORMAT_R16G16B16A16_SFLOAT, "RGBA16F RT", VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT},
			{VK_FORMAT_R32G32B32A32_SFLOAT, "RGBA32F RT", VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT},
		};
		for (size_t k = 0; k < sizeof fm / sizeof *fm; k++) { VkFormatProperties fp; vkGetPhysicalDeviceFormatProperties(pd[i], fm[k].f, &fp);
			printf("  Format %-21s %s\n", fm[k].n, (fp.optimalTilingFeatures & fm[k].need) == fm[k].need ? "ja" : "NEIN"); }
		uint32_t nq = 0; vkGetPhysicalDeviceQueueFamilyProperties(pd[i], &nq, 0);
		printf("  Queue-Familien: %u\n", nq);
	}
	vkDestroyInstance(inst, 0);
	return 0;
}
