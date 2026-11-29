#pragma once
#include <string>
#include <vector>

struct Game {
	std::string id;          // TITEL-ID (Ordnername)
	std::string title;       // aus param.sfo, sonst die ID
	std::string version;     // APP_VER
	std::string dir;         // voller Pfad auf dem Tablet
	std::string icon_path;
	bool native_ready = false;   // start-native.sh vorhanden
	bool recomp_ready = false;   // start.sh vorhanden
	bool needs_rebuild = false;  // missed_functions.txt nicht leer
	unsigned char *icon_px = nullptr;
	int icon_w = 0, icon_h = 0;
};

std::vector<Game> scan_games(const std::string &root);
void free_icons(std::vector<Game> &games);
