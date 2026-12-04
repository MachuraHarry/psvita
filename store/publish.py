#!/usr/bin/env python3
"""Pack a title the way vita-native.sh leaves it on the tablet.

The store keeps that tree and nothing else: no PKG, no RIF, no ELF.
Saves, trophies and the shared sa0 font link are not part of a package.
"""
import hashlib
import json
import os
import re
import shutil
import struct
import sys
import time

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def human(n):
    for unit in ("B", "KB", "MB", "GB"):
        if n < 1000 or unit == "GB":
            return "%.1f %s" % (n, unit) if unit != "B" else "%d B" % n
        n /= 1000.0


class Progress:
    """What a step works through, on stderr: its size first, then at most every 2 s how far it is (amount, share,
    rate, time left, the file at hand), and the time it took."""

    def __init__(self, what, files):
        self.what, self.files = what, len(files)
        self.total = sum(size for _, _, size in files)
        self.done = self.n = 0
        self.t0 = self.last = time.time()
        print("%s: %d files, %s" % (what, self.files, human(self.total)), file=sys.stderr, flush=True)

    def add(self, size, name):
        self.done += size
        self.n += 1
        now = time.time()
        if now - self.last >= 2 or self.n == self.files:
            self.last = now
            el = now - self.t0
            rate = self.done / el if el > 0 else 0
            left = (self.total - self.done) / rate if rate > 0 else 0
            share = 100.0 * self.done / self.total if self.total else 100.0
            print("  %s of %s (%3.0f %%), %d/%d files, %s/s, ~%.0f s left  %s"
                  % (human(self.done), human(self.total), share, self.n, self.files, human(rate), left, name),
                  file=sys.stderr, flush=True)

    def end(self):
        print("  %s: done in %.1f s" % (self.what, time.time() - self.t0), file=sys.stderr, flush=True)


def tree_files(src, skip_elf=False):
    """(source path, relative path, size) of every file under src, following links, as vita-native.sh's tar -h takes them."""
    out = []
    for dirpath, dirnames, filenames in os.walk(src, followlinks=True):
        rel = os.path.relpath(dirpath, src)
        for name in filenames:
            if skip_elf and name.endswith(".elf"):
                continue
            sp = os.path.join(dirpath, name)
            if os.path.islink(sp) and not os.path.exists(sp):
                continue
            out.append((sp, name if rel == "." else os.path.join(rel, name), os.path.getsize(sp)))
    return out


def copy_tree(src, dst, skip_elf=False, what=None):
    """Copy files, following links, the same way vita-native.sh's tar -h does (what: show progress under that name)."""
    files = tree_files(src, skip_elf)
    progress = Progress(what, files) if what else None
    for sp, rp, size in files:
        tp = os.path.join(dst, rp)
        os.makedirs(os.path.dirname(tp), exist_ok=True)
        shutil.copy2(sp, tp, follow_symlinks=True)
        if progress:
            progress.add(size, rp)
    if progress:
        progress.end()


def write_package(files_dir, meta, manifest_dir):
    todo = tree_files(files_dir)
    progress = Progress("checksums (SHA-256) of %s" % files_dir, todo)
    files = []
    for full, rp, size in todo:
        st = os.stat(full)
        files.append({
            "path": rp.replace(os.sep, "/"),
            "size": st.st_size,
            "sha256": sha256_file(full),
            "mode": st.st_mode & 0o777,
        })
        progress.add(size, rp)
    progress.end()
    files.sort(key=lambda x: x["path"])
    manifest = dict(meta)
    manifest["bytes"] = sum(f["size"] for f in files)
    manifest["files"] = files
    os.makedirs(manifest_dir, exist_ok=True)
    with open(os.path.join(manifest_dir, "meta.json"), "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=1)
        f.write("\n")
    with open(os.path.join(manifest_dir, "manifest.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=1)
        f.write("\n")
    return manifest


def sfo_value(path, key):
    if not os.path.isfile(path):
        return ""
    data = open(path, "rb").read()
    if len(data) < 20:
        return ""
    _, _, key_off, data_off, count = struct.unpack_from("<4sIIII", data, 0)
    for i in range(count):
        koff, _, ln, _, doff = struct.unpack_from("<HHIII", data, 20 + 16 * i)
        name = data[key_off + koff:data.index(b"\0", key_off + koff)].decode()
        if name == key:
            return data[data_off + doff:data_off + doff + ln].split(b"\0", 1)[0].decode("utf-8", "replace")
    return ""


def clean_version(version):
    # "00.61".lstrip("0") wurde zu ".61". Vor dem Punkt bleibt eine Ziffer stehen.
    v = (version or "").strip()
    while v.startswith("0") and len(v) > 1 and v[1] != ".":
        v = v[1:]
    if v.startswith("."):
        v = "0" + v
    return v or "1.00"


def title_meta(app, title_id):
    game_json = os.path.join(app, "game.json")
    title, version = title_id, "1.00"
    if os.path.isfile(game_json):
        g = json.load(open(game_json, encoding="utf-8"))
        title = g.get("title") or title
        version = g.get("version") or version
    return {"id": title_id, "title": title, "version": clean_version(version)}


def start_script(repo, title_id, modules, entry):
    text = open(os.path.join(repo, "native32", "start-native.osu.sh"), encoding="utf-8").read()
    modimgs = ",".join(m + ".img" for m in modules)
    text = re.sub(r"RECOMP_MODULES=[^ ]*", "RECOMP_MODULES=" + modimgs, text)
    text = re.sub(r"RECOMP_TITLE=[A-Z0-9]*", "RECOMP_TITLE=" + title_id, text)
    text = re.sub(r"game\.img [0-9a-f]* ", "game.img %s " % entry, text)
    text = re.sub(r"^# osu!octave.*", "# %s im direkten Modus (vita-native.sh)" % title_id, text, count=1, flags=re.M)
    if title_id == "DEMO00001":
        text = text.replace("exec ", "export RECOMP_GAME_OPTIONS=online\nexec ", 1)
    return text


def modules_of(pack_toml):
    text = open(pack_toml, encoding="utf-8").read()
    m = re.search(r'^MODULES\s*=\s*"(.*)"', text, re.M)
    if not m or not m.group(1).strip():
        return []
    return m.group(1).split()


def entry_of(analysis):
    data = json.load(open(analysis, encoding="utf-8"))
    return "%x" % (data["functions"]["module_start"] & ~1)


def publish(title_id, repo=REPO, dump=None, store=None):
    dump = dump or os.environ.get("ATIV_DUMP") or os.path.join(repo, "library")
    store = store or os.environ.get("PHOENIX_STORE") or os.environ.get("NATIV_STORE") or os.path.join(repo, "store", "library")
    work = os.path.join(dump, "decrypted", title_id)
    native = os.path.join(work, "native")
    app = os.path.join(work, "app0_patched" if os.path.isdir(os.path.join(work, "app0_patched")) else "app0")
    if not os.path.isdir(native) or not os.path.isdir(app):
        sys.exit("%s: missing native images or app0 (run vita-native.sh first)" % title_id)
    pack = os.path.join(dump, "packs", title_id, "pack.toml")
    analysis = os.path.join(work, "analysis", "eboot.data.json")
    modules = modules_of(pack) if os.path.isfile(pack) else []
    entry = entry_of(analysis)

    base = os.path.join(store, "packages", title_id, "base")
    files_dir = os.path.join(base, "files")
    if os.path.isdir(files_dir):
        shutil.rmtree(files_dir)
    os.makedirs(files_dir)
    for name in os.listdir(native):
        sp = os.path.join(native, name)
        if os.path.isfile(sp):
            shutil.copy2(sp, os.path.join(files_dir, name))
    script = os.path.join(files_dir, "start-native.sh")
    with open(script, "w", encoding="utf-8") as f:
        f.write(start_script(repo, title_id, modules, entry))
    os.chmod(script, 0o755)
    copy_tree(app, os.path.join(files_dir, "fs", "app0"), skip_elf=True, what="copy %s -> %s" % (app, files_dir))
    meta = title_meta(app, title_id)
    meta["kind"] = "base"
    man = write_package(files_dir, meta, base)

    dlcs = []
    addcont = os.path.join(work, "addcont")
    if os.path.isdir(addcont):
        for name in sorted(os.listdir(addcont)):
            src = os.path.join(addcont, name)
            if not os.path.isdir(src):
                continue
            dlc_dir = os.path.join(store, "packages", title_id, "dlc", name)
            dlc_files = os.path.join(dlc_dir, "files")
            if os.path.isdir(dlc_files):
                shutil.rmtree(dlc_files)
            copy_tree(src, os.path.join(dlc_files, "fs", "addcont0", name), skip_elf=True, what="copy DLC %s" % name)
            dmeta = {"id": name, "title": name, "version": meta["version"], "kind": "dlc", "game": title_id}
            title = sfo_value(os.path.join(src, "sce_sys", "param.sfo"), "TITLE")
            if title:
                dmeta["title"] = title
            dm = write_package(dlc_files, dmeta, dlc_dir)
            dlcs.append((name, dm["bytes"]))
    return man, dlcs


def main(argv):
    if len(argv) != 2:
        sys.exit("usage: store-publish.sh <TITLE-ID>")
    man, dlcs = publish(argv[1])
    print("%s: %s, %d files, %d bytes" % (man["id"], man["title"], len(man["files"]), man["bytes"]))
    for name, size in dlcs:
        print("  dlc %s: %d bytes" % (name, size))


if __name__ == "__main__":
    main(sys.argv)
