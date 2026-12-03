/* shaderstat: übersetzte Shader (RECOMP_SPIRV_DUMP) offline vom echten Treiber kompilieren lassen, ohne das Spiel.
 *
 *   BIFROST_MESA_DEBUG=shaderdb MESA_SHADER_CACHE_DISABLE=true PAN_I_WANT_A_BROKEN_VULKAN_DRIVER=1 \
 *     ~/vita/rt32/run32 ./shaderstat <vs.spv> [fs.spv] ...
 *
 * Das Device verlangt dieselben Features wie die Runtime (robustBufferAccess, fragmentStoresAndAtomics,
 * dynamicRendering). Ohne robustBufferAccess verpackt PanVK auf Bifrost keine SSBO-Loads in Verzweigungen,
 * und die Taktzahlen liegen unter dem, was das Spiel wirklich ausführt.
 *
 * Offline auf dem Laptop (PanVK + drm-shim, Mali-G71): PAN_GPU_ID=6000, siehe tests/shaderstat/build-host.sh.
 *
 * Je Argumentgruppe eine Grafik-Pipeline: ein Vertex-Shader allein (Rasterizer aus) oder ein Paar "vs.spv,fs.spv".
 * Die Bindungen (Set/Binding, Uniform-/Storage-Buffer, Textur+Sampler) liest das Programm aus dem SPIR-V selbst; keine
 * Vertex-Attribute (die Runtime holt alles per gl_VertexIndex aus Storage-Buffern). Mesa schreibt mit
 * BIFROST_MESA_DEBUG=shaderdb je Shader eine Zeile mit Befehlen, Takten und Registern nach stderr. */
#define VK_NO_PROTOTYPES
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <vulkan/vulkan.h>

#define VKF(n) static PFN_##n n
VKF(vkGetInstanceProcAddr); VKF(vkCreateInstance); VKF(vkEnumeratePhysicalDevices); VKF(vkCreateDevice); VKF(vkGetDeviceProcAddr);
VKF(vkGetPhysicalDeviceFeatures2);
VKF(vkCreateShaderModule); VKF(vkCreateDescriptorSetLayout); VKF(vkCreatePipelineLayout); VKF(vkCreateGraphicsPipelines);
VKF(vkDestroyPipeline); VKF(vkDestroyShaderModule); VKF(vkDestroyPipelineLayout); VKF(vkDestroyDescriptorSetLayout);

static uint32_t *load(const char *p, size_t *n) {
	FILE *f = fopen(p, "rb"); if (!f) { perror(p); return 0; }
	fseek(f, 0, SEEK_END); long len = ftell(f); fseek(f, 0, SEEK_SET);
	uint32_t *w = malloc(len); if (fread(w, 1, len, f) != (size_t)len) { fclose(f); free(w); return 0; }
	fclose(f); *n = len / 4; return w;
}
typedef struct { uint32_t set, binding; VkDescriptorType type; } Bind;
/* the module's descriptor bindings: OpDecorate DescriptorSet/Binding on OpVariables, typed by their pointer's storage class */
static int bindings(const uint32_t *w, size_t n, Bind *out, int max) {
	enum { MAXID = 1 << 16 };
	static int32_t set[MAXID], bnd[MAXID], ptr_sc[MAXID], var_ptr[MAXID], ptr_type[MAXID], is_img[MAXID];
	memset(set, -1, sizeof set); memset(bnd, -1, sizeof bnd); memset(ptr_sc, -1, sizeof ptr_sc); memset(var_ptr, 0, sizeof var_ptr); memset(ptr_type, 0, sizeof ptr_type); memset(is_img, 0, sizeof is_img);
	for (size_t i = 5; i < n; ) {
		uint32_t op = w[i] & 0xffff, len = w[i] >> 16; if (!len) break;
		if (op == 71 && len >= 4 && w[i + 1] < MAXID) { if (w[i + 2] == 34) set[w[i + 1]] = w[i + 3]; if (w[i + 2] == 33) bnd[w[i + 1]] = w[i + 3]; }   /* OpDecorate */
		if (op == 32 && len >= 4 && w[i + 1] < MAXID) { ptr_sc[w[i + 1]] = w[i + 2]; ptr_type[w[i + 1]] = w[i + 3]; }   /* OpTypePointer */
		if ((op == 27 || op == 25 || op == 26) && w[i + 1] < MAXID) is_img[w[i + 1]] = 1;   /* OpTypeSampledImage, OpTypeImage, OpTypeSampler */
		if (op == 59 && len >= 4 && w[i + 2] < MAXID) var_ptr[w[i + 2]] = w[i + 1];   /* OpVariable */
		i += len;
	}
	int k = 0;
	for (int id = 0; id < MAXID && k < max; id++) {
		if (set[id] < 0 || bnd[id] < 0 || !var_ptr[id]) continue;
		int sc = ptr_sc[var_ptr[id]];
		VkDescriptorType t = sc == 2 ? VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC : sc == 12 ? VK_DESCRIPTOR_TYPE_STORAGE_BUFFER : VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
		if (sc == 0 && !is_img[ptr_type[var_ptr[id]]]) continue;
		out[k++] = (Bind){ (uint32_t)set[id], (uint32_t)bnd[id], t };
	}
	return k;
}

int main(int argc, char **argv) {
	if (argc < 2) { fprintf(stderr, "usage: %s <vs.spv>[,<fs.spv>] ...\n", argv[0]); return 1; }
	void *lib = dlopen("libvulkan.so.1", RTLD_NOW); if (!lib) { fprintf(stderr, "%s\n", dlerror()); return 1; }
	vkGetInstanceProcAddr = (PFN_vkGetInstanceProcAddr)dlsym(lib, "vkGetInstanceProcAddr");
#define IGET(n) n = (PFN_##n)vkGetInstanceProcAddr(inst, #n)
	VkInstance inst = 0; IGET(vkCreateInstance);
	VkApplicationInfo ai = { .sType = VK_STRUCTURE_TYPE_APPLICATION_INFO, .apiVersion = VK_API_VERSION_1_3 };
	VkInstanceCreateInfo ici = { .sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pApplicationInfo = &ai };
	if (vkCreateInstance(&ici, 0, &inst)) { fprintf(stderr, "no instance\n"); return 1; }
	IGET(vkEnumeratePhysicalDevices); IGET(vkCreateDevice); IGET(vkGetDeviceProcAddr); IGET(vkGetPhysicalDeviceFeatures2);
	uint32_t np = 1; VkPhysicalDevice pd; if (vkEnumeratePhysicalDevices(inst, &np, &pd) < 0 || !np) { fprintf(stderr, "no device\n"); return 1; }
	VkPhysicalDeviceVulkan13Features have13 = { .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES };
	VkPhysicalDeviceFeatures2 have = { .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2, .pNext = &have13 };
	vkGetPhysicalDeviceFeatures2(pd, &have);
	fprintf(stderr, "device features: robustBufferAccess %d, fragmentStoresAndAtomics %d, dynamicRendering %d\n",
	        have.features.robustBufferAccess, have.features.fragmentStoresAndAtomics, have13.dynamicRendering);
	if (!have.features.robustBufferAccess || !have.features.fragmentStoresAndAtomics || !have13.dynamicRendering) {
		fprintf(stderr, "device is missing a feature the runtime enables; cycles would not match the game\n"); return 1;
	}
	float prio = 1; VkDeviceQueueCreateInfo qci = { .sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, .queueCount = 1, .pQueuePriorities = &prio };
	VkPhysicalDeviceVulkan13Features f13 = { .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES, .dynamicRendering = VK_TRUE };
	VkPhysicalDeviceFeatures2 en = { .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2, .pNext = &f13 };
	en.features.robustBufferAccess = VK_TRUE; en.features.fragmentStoresAndAtomics = VK_TRUE;
	VkDeviceCreateInfo dci = { .sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, .pNext = &en, .queueCreateInfoCount = 1, .pQueueCreateInfos = &qci };
	VkDevice dev; if (vkCreateDevice(pd, &dci, 0, &dev)) { fprintf(stderr, "no logical device\n"); return 1; }
#define DGET(n) n = (PFN_##n)vkGetDeviceProcAddr(dev, #n)
	DGET(vkCreateShaderModule); DGET(vkCreateDescriptorSetLayout); DGET(vkCreatePipelineLayout); DGET(vkCreateGraphicsPipelines);
	DGET(vkDestroyPipeline); DGET(vkDestroyShaderModule); DGET(vkDestroyPipelineLayout); DGET(vkDestroyDescriptorSetLayout);

	for (int a = 1; a < argc; a++) {
		char spec[1024]; snprintf(spec, sizeof spec, "%s", argv[a]);
		char *fsp = strchr(spec, ','); if (fsp) *fsp++ = 0;
		const char *paths[2] = { spec, fsp }; VkShaderModule mod[2] = {0}; Bind b[64]; int nb = 0;
		for (int s = 0; s < 2 && paths[s]; s++) {
			size_t n; uint32_t *w = load(paths[s], &n); if (!w) continue;
			Bind sb[32]; int k = bindings(w, n, sb, 32);
			for (int i = 0; i < k; i++) { int dup = 0; for (int j = 0; j < nb; j++) if (b[j].set == sb[i].set && b[j].binding == sb[i].binding) dup = 1; if (!dup && nb < 64) b[nb++] = sb[i]; }
			VkShaderModuleCreateInfo sci = { .sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, .codeSize = n * 4, .pCode = w };
			vkCreateShaderModule(dev, &sci, 0, &mod[s]); free(w);
		}
		if (!mod[0]) continue;
		VkDescriptorSetLayout sl[4]; VkDescriptorSetLayoutBinding lb[4][32]; uint32_t nlb[4] = {0};
		for (int i = 0; i < nb; i++) if (b[i].set < 4 && nlb[b[i].set] < 32)
			lb[b[i].set][nlb[b[i].set]++] = (VkDescriptorSetLayoutBinding){ b[i].binding, b[i].type, 1, VK_SHADER_STAGE_ALL_GRAPHICS, 0 };
		for (int s = 0; s < 4; s++) { VkDescriptorSetLayoutCreateInfo lci = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, .bindingCount = nlb[s], .pBindings = lb[s] }; vkCreateDescriptorSetLayout(dev, &lci, 0, &sl[s]); }
		VkPushConstantRange pcr = { VK_SHADER_STAGE_ALL_GRAPHICS, 0, 256 };   /* (ubo2push.py's experiments: the uniform block as push constants) */
		VkPipelineLayoutCreateInfo plci = { .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, .setLayoutCount = 4, .pSetLayouts = sl, .pushConstantRangeCount = 1, .pPushConstantRanges = &pcr };
		VkPipelineLayout pl; vkCreatePipelineLayout(dev, &plci, 0, &pl);
		VkPipelineShaderStageCreateInfo st[2] = {
			{ .sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_VERTEX_BIT, .module = mod[0], .pName = "main" },
			{ .sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_FRAGMENT_BIT, .module = mod[1], .pName = "main" } };
		VkPipelineVertexInputStateCreateInfo vi = { .sType = VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO };
		VkPipelineInputAssemblyStateCreateInfo ia = { .sType = VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO, .topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST };
		VkPipelineViewportStateCreateInfo vp = { .sType = VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO, .viewportCount = 1, .scissorCount = 1 };
		VkPipelineRasterizationStateCreateInfo rs = { .sType = VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO, .rasterizerDiscardEnable = mod[1] ? VK_FALSE : VK_TRUE, .lineWidth = 1 };
		VkPipelineMultisampleStateCreateInfo ms = { .sType = VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO, .rasterizationSamples = VK_SAMPLE_COUNT_1_BIT };
		VkPipelineColorBlendAttachmentState cba = { .colorWriteMask = 0xf };
		VkPipelineColorBlendStateCreateInfo cb = { .sType = VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO, .attachmentCount = 1, .pAttachments = &cba };
		VkDynamicState dyn[2] = { VK_DYNAMIC_STATE_VIEWPORT, VK_DYNAMIC_STATE_SCISSOR };
		VkPipelineDynamicStateCreateInfo ds = { .sType = VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO, .dynamicStateCount = 2, .pDynamicStates = dyn };
		VkFormat cf = VK_FORMAT_R8G8B8A8_UNORM;
		VkPipelineRenderingCreateInfo ri = { .sType = VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO, .colorAttachmentCount = 1, .pColorAttachmentFormats = &cf };
		VkGraphicsPipelineCreateInfo gci = { .sType = VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO, .pNext = &ri, .stageCount = mod[1] ? 2 : 1, .pStages = st,
			.pVertexInputState = &vi, .pInputAssemblyState = &ia, .pViewportState = &vp, .pRasterizationState = &rs, .pMultisampleState = &ms,
			.pColorBlendState = mod[1] ? &cb : 0, .pDynamicState = &ds, .layout = pl };
		fprintf(stderr, "== %s%s%s (%d bindings)\n", paths[0], paths[1] ? " + " : "", paths[1] ? paths[1] : "", nb);
		VkPipeline p; VkResult r = vkCreateGraphicsPipelines(dev, 0, 1, &gci, 0, &p);
		if (r) fprintf(stderr, "   pipeline failed: %d\n", r); else vkDestroyPipeline(dev, p, 0);
		vkDestroyPipelineLayout(dev, pl, 0);
		for (int s = 0; s < 4; s++) vkDestroyDescriptorSetLayout(dev, sl[s], 0);
		for (int s = 0; s < 2; s++) if (mod[s]) vkDestroyShaderModule(dev, mod[s], 0);
	}
	return 0;
}
