#pragma once
#include <string>

// Einen UTF-8-String aus einer param.sfo lesen (TITLE, TITLE_ID, APP_VER, ...).
bool sfo_read_string(const std::string &path, const char *key, std::string &out);
