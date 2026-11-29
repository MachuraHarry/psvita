// Minimal-Parser für param.sfo (PSF-Format, wie ihn Nativs vitadecrypt/sfo.py liest):
// Header + Index (16 Byte pro Eintrag) + Schlüsseltabelle + Datentabelle.
#include "sfo.h"
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <vector>

static uint16_t le16(const unsigned char *p) { return (uint16_t)(p[0] | (p[1] << 8)); }
static uint32_t le32(const unsigned char *p) { return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24); }

bool sfo_read_string(const std::string &path, const char *key, std::string &out) {
	FILE *f = fopen(path.c_str(), "rb");
	if (!f) return false;
	if (fseek(f, 0, SEEK_END)) { fclose(f); return false; }
	long len = ftell(f);
	if (len < 20 || fseek(f, 0, SEEK_SET)) { fclose(f); return false; }
	std::vector<unsigned char> d((size_t)len);
	if (fread(d.data(), 1, (size_t)len, f) != (size_t)len) { fclose(f); return false; }
	fclose(f);

	if (le32(d.data()) != 0x46535000u) return false;   // "\0PSF"
	uint32_t kt = le32(d.data() + 8), dt = le32(d.data() + 12), n = le32(d.data() + 16);
	if (kt > d.size() || dt > d.size() || n > 4096 || 20ull + 16ull * n > d.size()) return false;

	for (uint32_t i = 0; i < n; i++) {
		const unsigned char *e = d.data() + 20 + 16 * i;
		uint32_t ko = le16(e), len = le32(e + 4), off = le32(e + 12);
		// Die Schlüssellänge steht nicht im Eintrag: sie ist der Abstand zum nächsten Schlüssel
		// (der letzte geht bis zum Anfang der Datentabelle).
		uint32_t next = (i + 1 < n) ? le16(d.data() + 20 + 16 * (i + 1)) : (dt - kt);
		if (ko >= next || kt + next > d.size()) continue;
		const char *k = (const char *)d.data() + kt + ko;
		size_t kn = next - ko - 1;
		if (kn != strlen(key) || memcmp(k, key, kn)) continue;
		if (dt + off > d.size() || len > d.size() - dt - off) return false;
		while (len && d[dt + off + len - 1] == 0) len--;
		out.assign((const char *)d.data() + dt + off, len);
		return true;
	}
	return false;
}
