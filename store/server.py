#!/usr/bin/env python3
"""Serve a Phoenix store on the local network only.

Binds one LAN address. Refuses every connection whose peer is not a private
address, so a port forward from the internet still gets nothing. No account,
no Sony catalog, no PKG.
"""
import json
import os
import socket
import struct
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from hmac import compare_digest
from urllib.parse import unquote

PORT = 8765
SERVICE = "_phoenixstore._tcp.local"


def is_private(ip):
    try:
        packed = socket.inet_aton(ip)
    except OSError:
        return False
    n = struct.unpack("!I", packed)[0]
    if (n & 0xFFFF0000) == 0xC0A80000:  # 192.168.0.0/16
        return True
    if (n & 0xFF000000) == 0x0A000000:  # 10.0.0.0/8
        return True
    if (n & 0xFFF00000) == 0xAC100000:  # 172.16.0.0/12
        return True
    return False


def lan_ipv4():
    """Address used to reach the local gateway, not a public or loopback one."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("192.168.178.1", 9))
        ip = s.getsockname()[0]
    except OSError:
        ip = ""
    finally:
        s.close()
    if ip and is_private(ip):
        return ip
    return ""


def ensure_token(root):
    path = os.path.join(root, "token")
    if os.path.isfile(path):
        return open(path, encoding="utf-8").read().strip()
    token = os.urandom(24).hex()
    os.makedirs(root, exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(token + "\n")
    os.chmod(path, 0o600)
    return token


def sfo_fields(path):
    """TITLE, CATEGORY, PARENTAL_LEVEL, CONTENT_ID ... from a param.sfo (strings and 32-bit numbers)."""
    out = {}
    try:
        data = open(path, "rb").read()
    except OSError:
        return out
    if len(data) < 20 or data[:4] != b"\0PSF":
        return out
    _, _, key_off, data_off, count = struct.unpack_from("<4sIIII", data, 0)
    for i in range(count):
        if 20 + 16 * (i + 1) > len(data):
            break
        koff, fmt, ln, _, doff = struct.unpack_from("<HHIII", data, 20 + 16 * i)
        k0 = key_off + koff
        if k0 >= len(data):
            continue
        end = data.find(b"\0", k0)
        name = data[k0:end if end >= 0 else len(data)].decode("latin-1")
        raw = data[data_off + doff:data_off + doff + ln]
        if fmt == 0x0404 and len(raw) >= 4:
            out[name] = struct.unpack_from("<I", raw)[0]
        else:
            out[name] = raw.split(b"\0", 1)[0].decode("utf-8", "replace")
    return out


# Region aus dem Präfix der Titel-ID (PCSB = Europa, PCSE/PCSA = Amerika, PCSG/PCSC = Japan, PCSH/PCSD = Asien)
REGIONS = {"PCSB": "Europa", "PCSF": "Europa", "PCSE": "Amerika", "PCSA": "Amerika", "PCSG": "Japan",
           "PCSC": "Japan", "PCSH": "Asien", "PCSD": "Asien"}


def load_info(root, tid):
    """Optionale Angaben, von Hand gepflegt: <root>/info/<ID>.json (description, genre, publisher, year)."""
    path = os.path.join(root, "info", tid + ".json")
    if not os.path.isfile(path):
        return {}
    try:
        info = json.load(open(path, encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    keep = {}
    for key in ("description", "genre", "publisher", "year"):
        v = info.get(key)
        if isinstance(v, (str, int)) and str(v).strip():
            keep[key] = str(v).strip()[:4000]
    return keep


def build_catalog(root):
    games = []
    packages = os.path.join(root, "packages")
    if not os.path.isdir(packages):
        return {"games": []}
    for tid in sorted(os.listdir(packages)):
        base = os.path.join(packages, tid, "base", "meta.json")
        if not os.path.isfile(base):
            continue
        meta = json.load(open(base, encoding="utf-8"))
        manifest = json.load(open(os.path.join(packages, tid, "base", "manifest.json"), encoding="utf-8"))
        dlcs = []
        droot = os.path.join(packages, tid, "dlc")
        if os.path.isdir(droot):
            for name in sorted(os.listdir(droot)):
                mp = os.path.join(droot, name, "manifest.json")
                if not os.path.isfile(mp):
                    continue
                dm = json.load(open(mp, encoding="utf-8"))
                dlcs.append({"id": name, "title": dm.get("title") or name, "bytes": dm.get("bytes") or 0})
        sfo = sfo_fields(os.path.join(packages, tid, "base", "files", "fs", "app0", "sce_sys", "param.sfo"))
        entry = {
            "id": tid,
            "title": meta.get("title") or tid,
            "version": meta.get("version") or "",
            "bytes": manifest.get("bytes") or 0,
            "dlcs": dlcs,
            "added": int(os.path.getmtime(base)),
            "region": REGIONS.get(tid[:4], ""),
            "category": sfo.get("CATEGORY", ""),
            "contentId": sfo.get("CONTENT_ID", ""),
        }
        if isinstance(sfo.get("PARENTAL_LEVEL"), int):
            entry["parental"] = sfo["PARENTAL_LEVEL"]
        entry.update(load_info(root, tid))
        games.append(entry)
    return {"games": games}


def safe_join(root, rel):
    # rel is already decoded once. A second unquote would turn a literal "%2e%2e" into "..".
    rel = rel.lstrip("/")
    if not rel or rel.startswith("/") or ".." in rel.split("/"):
        return None
    full = os.path.normpath(os.path.join(root, rel))
    root_n = os.path.normpath(root)
    if full != root_n and not full.startswith(root_n + os.sep):
        return None
    return full


class StoreHandler(BaseHTTPRequestHandler):
    server_version = "NativStore/1.0"

    def log_message(self, fmt, *args):
        sys.stderr.write("%s %s\n" % (self.client_address[0], fmt % args))

    def _reject(self, code, text):
        body = text.encode()
        self.send_response(code)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _peer_ok(self):
        ip = self.client_address[0]
        if is_private(ip):
            return True
        if ip == "127.0.0.1" and getattr(self.server, "trust_loopback", False):
            return True
        return False

    def _auth_ok(self):
        got = self.headers.get("Authorization", "")
        want = "Bearer " + self.server.token
        return compare_digest(got, want)

    def do_GET(self):
        if not self._peer_ok():
            self._reject(403, "only the local network\n")
            return
        if not self._auth_ok():
            self._reject(401, "unauthorized\n")
            return
        path = self.path.split("?", 1)[0]
        if path == "/catalog":
            body = json.dumps(build_catalog(self.server.root)).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)
            return
        full = self._file_for(path)
        if not full or not os.path.isfile(full):
            self._reject(404, "not found\n")
            return
        self._send_file(full)

    def _file_for(self, path):
        # /packages/<id>/base/manifest.json
        # /packages/<id>/base/files/<rel>
        # /packages/<id>/dlc/<dlc>/manifest.json
        # /packages/<id>/dlc/<dlc>/files/<rel>
        parts = [unquote(p) for p in path.split("/") if p]
        if any(p in ("", ".", "..") for p in parts):
            return None
        if len(parts) < 4 or parts[0] != "packages":
            return None
        tid, kind = parts[1], parts[2]
        if kind == "base":
            base = os.path.join(self.server.root, "packages", tid, "base")
            rest = parts[3:]
        elif kind == "dlc" and len(parts) >= 5:
            base = os.path.join(self.server.root, "packages", tid, "dlc", parts[3])
            rest = parts[4:]
        else:
            return None
        if not rest:
            return None
        if rest == ["manifest.json"]:
            return safe_join(base, "manifest.json")
        if rest[0] != "files":
            return None
        return safe_join(os.path.join(base, "files"), "/".join(rest[1:]))

    def _send_file(self, full):
        size = os.path.getsize(full)
        start, end = 0, size - 1
        status = 200
        range_h = self.headers.get("Range")
        if range_h and range_h.startswith("bytes="):
            spec = range_h[6:].split(",")[0]
            a, _, b = spec.partition("-")
            try:
                start = int(a) if a else 0
            except ValueError:
                start = 0
            if start < 0 or start >= size:
                self._reject(416, "bad range\n")
                return
            status = 206
        length = size - start
        self.send_response(status)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(length))
        if status == 206:
            self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, size))
        self.end_headers()
        with open(full, "rb") as f:
            f.seek(start)
            remaining = length
            while remaining:
                chunk = f.read(min(1024 * 1024, remaining))
                if not chunk:
                    break
                self.wfile.write(chunk)
                remaining -= len(chunk)


class ReuseServer(ThreadingHTTPServer):
    allow_reuse_address = True
    daemon_threads = True


def serve(root, bind, token, trust_loopback=False, port=PORT):
    # 127.0.0.1 is only for the self-test. A public address is refused even if the
    # kernel would accept it (a tunnel, a second routing table).
    if not is_private(bind) and bind != "127.0.0.1":
        raise OSError("refusing to listen on %s" % bind)
    httpd = ReuseServer((bind, port), StoreHandler)
    httpd.root = root
    httpd.token = token
    httpd.trust_loopback = trust_loopback
    return httpd


def advertise(ip):
    """Answer mDNS PTR queries for _phoenixstore._tcp so the tablet can find a new address."""
    try:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        sock.bind(("", 5353))
        mreq = struct.pack("4s4s", socket.inet_aton("224.0.0.251"), socket.inet_aton(ip))
        sock.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, mreq)
    except OSError as e:
        sys.stderr.write("mDNS off: %s\n" % e)
        return

    name = b"\x0dPhoenix Store"
    svc = b"\x0d_phoenixstore\x04_tcp\x05local\x00"
    host = b"\x0dphoenix-store\x05local\x00"

    def label(s):
        return name + svc if False else s

    def packet():
        # header: response, authoritative
        msg = struct.pack("!HHHHHH", 0, 0x8400, 0, 4, 0, 0)
        # PTR
        msg += svc + struct.pack("!HHIH", 12, 1, 120, len(name) + 1 + len(svc)) + name + svc
        # SRV
        target = name + svc
        srv = struct.pack("!HHH", 0, 0, PORT) + host
        msg += target + struct.pack("!HHIH", 33, 1, 120, len(srv)) + srv
        # A
        msg += host + struct.pack("!HHIH", 1, 1, 120, 4) + socket.inet_aton(ip)
        # TXT
        txt = b"\x00"
        msg += target + struct.pack("!HHIH", 16, 1, 120, len(txt)) + txt
        return msg

    blob = packet()
    while True:
        try:
            data, addr = sock.recvfrom(1500)
        except OSError:
            return
        if len(data) < 12:
            continue
        # any query mentioning the service name gets the same answer
        if b"_phoenixstore" in data:
            try:
                sock.sendto(blob, addr)
            except OSError:
                pass


def self_test():
    assert is_private("192.168.178.139")
    assert is_private("10.1.2.3")
    assert is_private("172.16.0.1") and is_private("172.31.255.255")
    assert not is_private("172.32.0.1")
    assert not is_private("8.8.8.8")
    assert not is_private("127.0.0.1")
    assert not is_private("1.2.3.4")
    import tempfile
    import urllib.error
    import urllib.request
    root = tempfile.mkdtemp(prefix="phoenix-store-")
    token = ensure_token(root)
    os.makedirs(os.path.join(root, "packages", "TEST00001", "base", "files"), exist_ok=True)
    open(os.path.join(root, "packages", "TEST00001", "base", "files", "hello.txt"), "w").write("ok\n")
    meta = {"id": "TEST00001", "title": "Test", "version": "1.00", "kind": "base"}
    man = {"id": "TEST00001", "title": "Test", "version": "1.00", "kind": "base", "bytes": 3,
           "files": [{"path": "hello.txt", "size": 3, "sha256": "x", "mode": 420}]}
    json.dump(meta, open(os.path.join(root, "packages", "TEST00001", "base", "meta.json"), "w"))
    json.dump(man, open(os.path.join(root, "packages", "TEST00001", "base", "manifest.json"), "w"))

    blocked = serve(root, "127.0.0.1", token, trust_loopback=False, port=0)
    threading.Thread(target=blocked.serve_forever, daemon=True).start()
    # The peer is loopback, which is not a LAN address: the internet-style check must fail.
    req = urllib.request.Request("http://127.0.0.1:%d/catalog" % blocked.server_address[1],
                                 headers={"Authorization": "Bearer " + token})
    try:
        urllib.request.urlopen(req, timeout=3)
        sys.exit("loopback was allowed")
    except urllib.error.HTTPError as e:
        if e.code != 403:
            sys.exit("expected 403, got %s" % e.code)
    blocked.shutdown()

    ok = serve(root, "127.0.0.1", token, trust_loopback=True, port=0)
    threading.Thread(target=ok.serve_forever, daemon=True).start()
    port = ok.server_address[1]
    base = "http://127.0.0.1:%d" % port
    try:
        urllib.request.urlopen(urllib.request.Request(base + "/catalog"), timeout=3)
        sys.exit("missing token was allowed")
    except urllib.error.HTTPError as e:
        if e.code != 401:
            sys.exit("expected 401, got %s" % e.code)
    cat = json.load(urllib.request.urlopen(urllib.request.Request(
        base + "/catalog", headers={"Authorization": "Bearer " + token}), timeout=3))
    assert cat["games"][0]["id"] == "TEST00001", cat
    body = urllib.request.urlopen(urllib.request.Request(
        base + "/packages/TEST00001/base/files/hello.txt",
        headers={"Authorization": "Bearer " + token, "Range": "bytes=1-"}), timeout=3).read()
    assert body == b"k\n", body
    # a public bind address is refused before listening
    try:
        serve(root, "8.8.8.8", token)
        sys.exit("public bind was accepted")
    except OSError:
        pass
    ok.shutdown()
    print("self-test ok")


def main(argv):
    if "--self-test" in argv:
        self_test()
        return
    root = os.environ.get("PHOENIX_STORE") or os.environ.get("NATIV_STORE") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "library")
    bind = lan_ipv4()
    trust = False
    args = argv[1:]
    if "--root" in args:
        root = args[args.index("--root") + 1]
    if "--bind" in args:
        bind = args[args.index("--bind") + 1]
    if "--trust-loopback" in args:
        trust = True
    port = PORT
    if "--port" in args:
        port = int(args[args.index("--port") + 1])
    if not bind or (not is_private(bind) and not (trust and bind == "127.0.0.1")):
        sys.exit("refusing to listen on %r (not a private LAN address)" % (bind,))
    if not is_private(bind) and not trust:
        sys.exit("refusing to listen on %r" % (bind,))
    os.makedirs(root, exist_ok=True)
    token = ensure_token(root)
    httpd = serve(root, bind, token, trust_loopback=trust, port=port)
    if port == PORT:
        threading.Thread(target=advertise, args=(bind,), daemon=True).start()
    print("store http://%s:%d  (%s)" % (bind, port, root), flush=True)
    print("token file %s" % os.path.join(root, "token"), flush=True)
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        return


if __name__ == "__main__":
    main(sys.argv)
