// Spiele finden: ~/vita/games/<ID>/ mit start-native.sh (direkt), start.sh (rekompiliert)
// oder wenigstens game.img. Titel/Version aus fs/app0/sce_sys/param.sfo, Cover aus icon0.png.
#include "games.h"
#include "sfo.h"
#include <algorithm>
#include <cctype>
#include <cerrno>
#include <cstdio>
#include <cstring>
#include <dirent.h>
#include <sys/stat.h>
#define STB_IMAGE_IMPLEMENTATION
#define STBI_ONLY_PNG
#include "stb/stb_image.h"

static bool exists(const std::string &p) { struct stat st; return stat(p.c_str(), &st) == 0; }
static bool nonempty(const std::string &p) { struct stat st; return stat(p.c_str(), &st) == 0 && st.st_size > 0; }

std::vector<Game> scan_games(const std::string &root) {
	std::vector<Game> out;
	DIR *d = opendir(root.c_str());
	if (!d) { fprintf(stderr, "[dashboard] %s: %s\n", root.c_str(), strerror(errno)); return out; }
	struct dirent *e;
	while ((e = readdir(d))) {
		if (e->d_name[0] == '.') continue;
		std::string dir = root + "/" + e->d_name;
		struct stat st;
		if (stat(dir.c_str(), &st) || !S_ISDIR(st.st_mode)) continue;
		const bool nat = exists(dir + "/start-native.sh"), recomp = exists(dir + "/start.sh");
		if (!nat && !recomp && !exists(dir + "/game.img")) continue;

		Game g;
		g.dir = dir;
		g.id = e->d_name;
		g.native_ready = nat;
		g.recomp_ready = recomp;
		g.needs_rebuild = nonempty(dir + "/missed_functions.txt");
		std::string sfo = dir + "/fs/app0/sce_sys/param.sfo";
		std::string v;
		if (sfo_read_string(sfo, "TITLE", g.title) && sfo_read_string(sfo, "APP_VER", v)) {
			while (!v.empty() && v[0] == '0') v.erase(v.begin());   // 01.12 -> 1.12
			g.version = v;
		}
		if (g.title.empty()) g.title = g.id;
		g.icon_path = dir + "/fs/app0/sce_sys/icon0.png";
		g.icon_px = stbi_load(g.icon_path.c_str(), &g.icon_w, &g.icon_h, nullptr, 4);
		if (!g.icon_px) fprintf(stderr, "[dashboard] kein icon0.png: %s\n", g.icon_path.c_str());
		out.push_back(std::move(g));
	}
	closedir(d);
	std::sort(out.begin(), out.end(), [](const Game &a, const Game &b) {
		std::string x = a.title, y = b.title;
		std::transform(x.begin(), x.end(), x.begin(), [](unsigned char c) { return (char)tolower(c); });
		std::transform(y.begin(), y.end(), y.begin(), [](unsigned char c) { return (char)tolower(c); });
		return x < y;
	});
	return out;
}

void free_icons(std::vector<Game> &games) {
	for (Game &g : games) { if (g.icon_px) stbi_image_free(g.icon_px); g.icon_px = nullptr; }
}
