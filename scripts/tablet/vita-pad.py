#!/usr/bin/env python3
"""vita-pad: das Handy als Gamepad für das Tablet.

Das Handy öffnet http://<tablet>:8080 im Browser und bekommt ein Gamepad (Steuerkreuz, zwei Sticks, Kreuz/Kreis/
Dreieck/Quadrat, L/R, Select/Start). Die Eingaben kommen per WebSocket hierher. Daraus wird ein virtuelles Gamepad
im System (Linux uinput), das sich als Xbox-360-Controller (045e:028e) ausgibt: SDL ordnet ihn ohne eigene Zuordnung
zu, also sehen ihn Nativ, alle Spiele und das Dashboard wie einen angeschlossenen Controller.

    vita-pad.py [--port 8080]        (Autostart: ~/.config/autostart/vita-pad.desktop)
Braucht Schreibrecht auf /dev/uinput (udev-Regel: GROUP="input", MODE="0660"). Nur Standardbibliothek.
"""
import argparse, base64, fcntl, hashlib, json, os, socket, struct, subprocess, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def notify(title, body):
    """Meldung an den Benachrichtigungsdienst der Sitzung (phoenix-notify); ohne ihn (oder ohne notify-send) still."""
    try:
        subprocess.Popen(["notify-send", "-a", "Handy-Gamepad", title, body], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError:
        pass

# ---- uinput (linux/uinput.h, linux/input-event-codes.h) ----
EV_SYN, EV_KEY, EV_ABS = 0x00, 0x01, 0x03
SYN_REPORT = 0
UI_SET_EVBIT, UI_SET_KEYBIT, UI_SET_ABSBIT = 0x40045564, 0x40045565, 0x40045567
UI_DEV_CREATE, UI_DEV_DESTROY = 0x5501, 0x5502
UI_DEV_SETUP, UI_ABS_SETUP = 0x405c5503, 0x401c5504
BUS_USB = 0x03
BTN = {"a": 0x130, "b": 0x131, "x": 0x133, "y": 0x134, "l": 0x136, "r": 0x137,
       "select": 0x13a, "start": 0x13b, "home": 0x13c, "l3": 0x13d, "r3": 0x13e}
ABS_X, ABS_Y, ABS_Z, ABS_RX, ABS_RY, ABS_RZ, ABS_HAT0X, ABS_HAT0Y = 0, 1, 2, 3, 4, 5, 0x10, 0x11
ABS_RANGE = {ABS_X: (-32768, 32767), ABS_Y: (-32768, 32767), ABS_RX: (-32768, 32767), ABS_RY: (-32768, 32767),
             ABS_Z: (0, 255), ABS_RZ: (0, 255), ABS_HAT0X: (-1, 1), ABS_HAT0Y: (-1, 1)}
EVENT = struct.Struct("llHHi")   # struct input_event: timeval aus zwei nativen long (24 Bytes beim 64-Bit-Python des Tablets)


class Pad:
    def __init__(self):
        self.fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
        fcntl.ioctl(self.fd, UI_SET_EVBIT, EV_KEY)
        fcntl.ioctl(self.fd, UI_SET_EVBIT, EV_ABS)
        for code in BTN.values():
            fcntl.ioctl(self.fd, UI_SET_KEYBIT, code)
        for code, (lo, hi) in ABS_RANGE.items():
            fcntl.ioctl(self.fd, UI_SET_ABSBIT, code)
            fuzz, flat = (0, 0) if hi <= 255 else (16, 128)
            # struct uinput_abs_setup { u16 code; struct input_absinfo { s32 value, min, max, fuzz, flat, res } }
            fcntl.ioctl(self.fd, UI_ABS_SETUP, struct.pack("HxxiiiiII", code, 0, lo, hi, fuzz, flat, 0))
        # struct uinput_setup { struct input_id { u16 bustype, vendor, product, version }; char name[80]; u32 ff_effects_max }
        name = b"Microsoft X-Box 360 pad (vita-pad)"
        fcntl.ioctl(self.fd, UI_DEV_SETUP, struct.pack("HHHH80sI", BUS_USB, 0x045e, 0x028e, 0x0114, name, 0))
        fcntl.ioctl(self.fd, UI_DEV_CREATE)
        self.lock = threading.Lock()

    def emit(self, events):
        with self.lock:
            buf = b"".join(EVENT.pack(0, 0, t, c, v) for t, c, v in events) + EVENT.pack(0, 0, EV_SYN, SYN_REPORT, 0)
            os.write(self.fd, buf)

    def apply(self, msg):
        """msg: {"b": {"a": 1, ...}} Knöpfe, {"s": [lx, ly, rx, ry]} Sticks -1..1, {"h": [x, y]} Steuerkreuz, {"t": [l2, r2]} 0..1"""
        ev = []
        for k, v in msg.get("b", {}).items():
            if k in BTN:
                ev.append((EV_KEY, BTN[k], 1 if v else 0))
        if "s" in msg:
            for code, v in zip((ABS_X, ABS_Y, ABS_RX, ABS_RY), msg["s"]):
                ev.append((EV_ABS, code, max(-32768, min(32767, int(round(float(v) * 32767))))))
        if "h" in msg:
            ev.append((EV_ABS, ABS_HAT0X, max(-1, min(1, int(msg["h"][0])))))
            ev.append((EV_ABS, ABS_HAT0Y, max(-1, min(1, int(msg["h"][1])))))
        if "t" in msg:
            ev.append((EV_ABS, ABS_Z, max(0, min(255, int(float(msg["t"][0]) * 255)))))
            ev.append((EV_ABS, ABS_RZ, max(0, min(255, int(float(msg["t"][1]) * 255)))))
        if ev:
            self.emit(ev)

    def release_all(self):
        self.emit([(EV_KEY, c, 0) for c in BTN.values()] + [(EV_ABS, c, 0) for c in (ABS_X, ABS_Y, ABS_RX, ABS_RY, ABS_Z, ABS_RZ, ABS_HAT0X, ABS_HAT0Y)])


PAD = None
PAGE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "vita-pad.html")
WS_GUID = b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


def ws_frames(sock):
    """Textrahmen eines WebSocket-Clients (RFC 6455, maskiert); Ping wird beantwortet, Close beendet."""
    def recv(n):
        b = b""
        while len(b) < n:
            c = sock.recv(n - len(b))
            if not c:
                raise ConnectionError
            b += c
        return b
    while True:
        h1, h2 = recv(2)
        op, n = h1 & 0x0F, h2 & 0x7F
        if n == 126:
            n = struct.unpack(">H", recv(2))[0]
        elif n == 127:
            n = struct.unpack(">Q", recv(8))[0]
        if n > 65536:
            raise ConnectionError
        mask = recv(4) if h2 & 0x80 else b"\0\0\0\0"
        data = bytes(b ^ mask[i % 4] for i, b in enumerate(recv(n)))
        if op == 8:
            return
        if op == 9:
            sock.sendall(bytes([0x8A, len(data)]) + data)
        elif op == 1:
            yield data.decode("utf-8", "replace")


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        pass

    def do_GET(self):
        if self.path.startswith("/ws") and self.headers.get("Upgrade", "").lower() == "websocket":
            key = self.headers.get("Sec-WebSocket-Key", "").encode()
            accept = base64.b64encode(hashlib.sha1(key + WS_GUID).digest()).decode()
            self.send_response(101)
            self.send_header("Upgrade", "websocket")
            self.send_header("Connection", "Upgrade")
            self.send_header("Sec-WebSocket-Accept", accept)
            self.end_headers()
            sock = self.connection
            sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            print(f"vita-pad: Handy verbunden ({self.client_address[0]})", flush=True)
            notify("Handy-Gamepad verbunden", f"Controller über den Browser ({self.client_address[0]})")
            try:
                for text in ws_frames(sock):
                    try:
                        PAD.apply(json.loads(text))
                    except (ValueError, TypeError, KeyError):
                        pass
            except (ConnectionError, OSError):
                pass
            finally:
                PAD.release_all()   # (Verbindung weg: nichts bleibt gedrückt)
                print("vita-pad: Handy getrennt", flush=True)
                notify("Handy-Gamepad getrennt", "Die Verbindung zum Browser ist beendet.")
            self.close_connection = True
            return
        if self.path in ("/", "/index.html"):
            body = open(PAGE, "rb").read()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)
            return
        self.send_error(404)


def main():
    global PAD
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8080)
    a = ap.parse_args()
    for i in range(30):   # (beim Anmelden kann die udev-Regel noch nicht gegriffen haben)
        try:
            PAD = Pad()
            break
        except PermissionError:
            if i == 29:
                sys.exit("vita-pad: kein Schreibrecht auf /dev/uinput (udev-Regel fehlt?)")
            time.sleep(1)
    srv = ThreadingHTTPServer(("0.0.0.0", a.port), Handler)
    srv.daemon_threads = True
    print(f"vita-pad: virtuelles Gamepad bereit, Handy-Browser: http://<tablet>:{a.port}", flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()
