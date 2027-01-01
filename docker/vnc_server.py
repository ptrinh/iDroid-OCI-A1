# SPDX-License-Identifier: GPL-3.0-or-later
"""A VNC (RFB 3.8) server beside the web viewer, for clients such as Apache Guacamole.

It serves the picture web-panel.py's PanelBridge already holds and sends the client's mouse and
keyboard the same way the web page's do. Nothing is encoded while no client asks for a frame.

  IDROID_VNC_PORT      port to listen on (the entrypoint sets 5900; 0 or unset: no VNC)
  IDROID_VNC_PASSWORD  VNC password (its first 8 bytes count, as the protocol has it). Unset:
                       no authentication, so publish the port on 127.0.0.1 only.
  IDROID_VNC_WIDTH     widest picture sent; a wider screen is scaled down (default: as the web
                       viewer, IDROID_WEB_WIDTH: 720 for a phone, 1280 for macOS)
  IDROID_VNC_CTRL_CMD  1: the client's Control keys arrive as Command (for a PC keyboard
                       driving macOS: Ctrl+C copies). Default 0.

Encodings sent, by what the client offers: Tight with JPEG rectangles (7; quality from
IDROID_WEB_QUALITY), else Zlib (6), else Raw. Guacamole offers Zlib by default and Tight when
the connection's "encodings" parameter names it ("tight zlib raw"), which is the one to use
over a slow link. Only the part of the screen that changed is sent.
"""

import io
import os
import socket
import struct
import threading
import time
import zlib

ENC_RAW, ENC_ZLIB, ENC_TIGHT, ENC_DESKTOP_SIZE = 0, 6, 7, -223
TILE = 64

# X11 keysym -> USB HID keyboard usage (page 0x07). A shifted symbol maps to its key: the
# client sends Shift itself.
KEYSYM_HID = {
    0xFF0D: 0x28, 0xFF1B: 0x29, 0xFF08: 0x2A, 0xFF09: 0x2B, 0x20: 0x2C, 0xFE20: 0x2B,
    0xFFFF: 0x4C, 0xFF63: 0x49, 0xFF50: 0x4A, 0xFF57: 0x4D, 0xFF55: 0x4B, 0xFF56: 0x4E,
    0xFF53: 0x4F, 0xFF51: 0x50, 0xFF54: 0x51, 0xFF52: 0x52, 0xFFE5: 0x39, 0xFF8D: 0x58,
    0xFFE3: 0xE0, 0xFFE1: 0xE1, 0xFFE9: 0xE2, 0xFFEB: 0xE3, 0xFFE7: 0xE3,
    0xFFE4: 0xE4, 0xFFE2: 0xE5, 0xFFEA: 0xE6, 0xFFEC: 0xE7, 0xFFE8: 0xE7, 0xFE03: 0xE6,
}
for _i, _c in enumerate("abcdefghijklmnopqrstuvwxyz"):
    KEYSYM_HID[ord(_c)] = KEYSYM_HID[ord(_c.upper())] = 0x04 + _i
for _i, (_c, _s) in enumerate(zip("1234567890", "!@#$%^&*()")):
    KEYSYM_HID[ord(_c)] = KEYSYM_HID[ord(_s)] = 0x1E + _i
for _u, _pair in {0x2D: "-_", 0x2E: "=+", 0x2F: "[{", 0x30: "]}", 0x31: "\\|", 0x33: ";:",
                  0x34: "'\"", 0x35: "`~", 0x36: ",<", 0x37: ".>", 0x38: "/?"}.items():
    for _c in _pair:
        KEYSYM_HID[ord(_c)] = _u
for _i in range(12):
    KEYSYM_HID[0xFFBE + _i] = 0x3A + _i  # F1..F12
for _i, _u in enumerate((0x62, 0x59, 0x5A, 0x5B, 0x5C, 0x5D, 0x5E, 0x5F, 0x60, 0x61)):
    KEYSYM_HID[0xFFB0 + _i] = _u  # keypad 0..9
KEYSYM_HID.update({0xFFAA: 0x55, 0xFFAB: 0x57, 0xFFAD: 0x56, 0xFFAE: 0x63, 0xFFAF: 0x54})


# --- DES, for VNC authentication only (one block, encrypt) -----------------------------------
_PC1 = (57, 49, 41, 33, 25, 17, 9, 1, 58, 50, 42, 34, 26, 18, 10, 2, 59, 51, 43, 35, 27, 19, 11,
        3, 60, 52, 44, 36, 63, 55, 47, 39, 31, 23, 15, 7, 62, 54, 46, 38, 30, 22, 14, 6, 61, 53,
        45, 37, 29, 21, 13, 5, 28, 20, 12, 4)
_PC2 = (14, 17, 11, 24, 1, 5, 3, 28, 15, 6, 21, 10, 23, 19, 12, 4, 26, 8, 16, 7, 27, 20, 13, 2,
        41, 52, 31, 37, 47, 55, 30, 40, 51, 45, 33, 48, 44, 49, 39, 56, 34, 53, 46, 42, 50, 36,
        29, 32)
_IP = (58, 50, 42, 34, 26, 18, 10, 2, 60, 52, 44, 36, 28, 20, 12, 4, 62, 54, 46, 38, 30, 22, 14,
       6, 64, 56, 48, 40, 32, 24, 16, 8, 57, 49, 41, 33, 25, 17, 9, 1, 59, 51, 43, 35, 27, 19,
       11, 3, 61, 53, 45, 37, 29, 21, 13, 5, 63, 55, 47, 39, 31, 23, 15, 7)
_FP = (40, 8, 48, 16, 56, 24, 64, 32, 39, 7, 47, 15, 55, 23, 63, 31, 38, 6, 46, 14, 54, 22, 62,
       30, 37, 5, 45, 13, 53, 21, 61, 29, 36, 4, 44, 12, 52, 20, 60, 28, 35, 3, 43, 11, 51, 19,
       59, 27, 34, 2, 42, 10, 50, 18, 58, 26, 33, 1, 41, 9, 49, 17, 57, 25)
_E = (32, 1, 2, 3, 4, 5, 4, 5, 6, 7, 8, 9, 8, 9, 10, 11, 12, 13, 12, 13, 14, 15, 16, 17, 16, 17,
      18, 19, 20, 21, 20, 21, 22, 23, 24, 25, 24, 25, 26, 27, 28, 29, 28, 29, 30, 31, 32, 1)
_P = (16, 7, 20, 21, 29, 12, 28, 17, 1, 15, 23, 26, 5, 18, 31, 10, 2, 8, 24, 14, 32, 27, 3, 9,
      19, 13, 30, 6, 22, 11, 4, 25)
_SHIFTS = (1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1)
_S = (
    (14, 4, 13, 1, 2, 15, 11, 8, 3, 10, 6, 12, 5, 9, 0, 7, 0, 15, 7, 4, 14, 2, 13, 1, 10, 6, 12,
     11, 9, 5, 3, 8, 4, 1, 14, 8, 13, 6, 2, 11, 15, 12, 9, 7, 3, 10, 5, 0, 15, 12, 8, 2, 4, 9, 1,
     7, 5, 11, 3, 14, 10, 0, 6, 13),
    (15, 1, 8, 14, 6, 11, 3, 4, 9, 7, 2, 13, 12, 0, 5, 10, 3, 13, 4, 7, 15, 2, 8, 14, 12, 0, 1,
     10, 6, 9, 11, 5, 0, 14, 7, 11, 10, 4, 13, 1, 5, 8, 12, 6, 9, 3, 2, 15, 13, 8, 10, 1, 3, 15,
     4, 2, 11, 6, 7, 12, 0, 5, 14, 9),
    (10, 0, 9, 14, 6, 3, 15, 5, 1, 13, 12, 7, 11, 4, 2, 8, 13, 7, 0, 9, 3, 4, 6, 10, 2, 8, 5, 14,
     12, 11, 15, 1, 13, 6, 4, 9, 8, 15, 3, 0, 11, 1, 2, 12, 5, 10, 14, 7, 1, 10, 13, 0, 6, 9, 8,
     7, 4, 15, 14, 3, 11, 5, 2, 12),
    (7, 13, 14, 3, 0, 6, 9, 10, 1, 2, 8, 5, 11, 12, 4, 15, 13, 8, 11, 5, 6, 15, 0, 3, 4, 7, 2, 12,
     1, 10, 14, 9, 10, 6, 9, 0, 12, 11, 7, 13, 15, 1, 3, 14, 5, 2, 8, 4, 3, 15, 0, 6, 10, 1, 13,
     8, 9, 4, 5, 11, 12, 7, 2, 14),
    (2, 12, 4, 1, 7, 10, 11, 6, 8, 5, 3, 15, 13, 0, 14, 9, 14, 11, 2, 12, 4, 7, 13, 1, 5, 0, 15,
     10, 3, 9, 8, 6, 4, 2, 1, 11, 10, 13, 7, 8, 15, 9, 12, 5, 6, 3, 0, 14, 11, 8, 12, 7, 1, 14, 2,
     13, 6, 15, 0, 9, 10, 4, 5, 3),
    (12, 1, 10, 15, 9, 2, 6, 8, 0, 13, 3, 4, 14, 7, 5, 11, 10, 15, 4, 2, 7, 12, 9, 5, 6, 1, 13,
     14, 0, 11, 3, 8, 9, 14, 15, 5, 2, 8, 12, 3, 7, 0, 4, 10, 1, 13, 11, 6, 4, 3, 2, 12, 9, 5, 15,
     10, 11, 14, 1, 7, 6, 0, 8, 13),
    (4, 11, 2, 14, 15, 0, 8, 13, 3, 12, 9, 7, 5, 10, 6, 1, 13, 0, 11, 7, 4, 9, 1, 10, 14, 3, 5,
     12, 2, 15, 8, 6, 1, 4, 11, 13, 12, 3, 7, 14, 10, 15, 6, 8, 0, 5, 9, 2, 6, 11, 13, 8, 1, 4,
     10, 7, 9, 5, 0, 15, 14, 2, 3, 12),
    (13, 2, 8, 4, 6, 15, 11, 1, 10, 9, 3, 14, 5, 0, 12, 7, 1, 15, 13, 8, 10, 3, 7, 4, 12, 5, 6,
     11, 0, 14, 9, 2, 7, 11, 4, 1, 9, 12, 14, 2, 0, 6, 10, 13, 15, 3, 5, 8, 2, 1, 14, 7, 4, 10, 8,
     13, 15, 12, 9, 0, 3, 5, 6, 11),
)


def _permute(value: int, table, width: int) -> int:
    out = 0
    for pos in table:
        out = (out << 1) | ((value >> (width - pos)) & 1)
    return out


def des_encrypt_block(key: bytes, block: bytes) -> bytes:
    k = _permute(int.from_bytes(key, "big"), _PC1, 64)
    c, d = k >> 28, k & 0xFFFFFFF
    subkeys = []
    for s in _SHIFTS:
        c = ((c << s) | (c >> (28 - s))) & 0xFFFFFFF
        d = ((d << s) | (d >> (28 - s))) & 0xFFFFFFF
        subkeys.append(_permute((c << 28) | d, _PC2, 56))
    v = _permute(int.from_bytes(block, "big"), _IP, 64)
    left, right = v >> 32, v & 0xFFFFFFFF
    for sk in subkeys:
        x = _permute(right, _E, 32) ^ sk
        f = 0
        for i in range(8):
            six = (x >> (42 - 6 * i)) & 0x3F
            row = ((six >> 4) & 2) | (six & 1)
            f = (f << 4) | _S[i][row * 16 + ((six >> 1) & 0xF)]
        left, right = right, left ^ _permute(f, _P, 32)
    return _permute((right << 32) | left, _FP, 64).to_bytes(8, "big")


def vnc_auth_response(password: str, challenge: bytes) -> bytes:
    """What a client answers to the 16-byte challenge: DES with the password as the key, each
    key byte's bits in reverse order (VNC's quirk)."""
    raw = password.encode("latin-1", "replace")[:8].ljust(8, b"\0")
    key = bytes(int(f"{b:08b}"[::-1], 2) for b in raw)
    return des_encrypt_block(key, challenge[:8]) + des_encrypt_block(key, challenge[8:16])


# --- the server ------------------------------------------------------------------------------
def changed_box(new, old, w: int, h: int):
    """The bounding box (x, y, w, h) of the TILE-sized tiles that differ between two RGBX
    frames, or None when they are the same."""
    stride = w * 4
    x0 = y0 = None
    x1 = y1 = 0
    a, b = memoryview(new), memoryview(old)
    for ty in range(0, h, TILE):
        rows = range(ty, min(ty + TILE, h))
        band = slice(ty * stride, min(ty + TILE, h) * stride)
        if a[band] == b[band]:
            continue
        for tx in range(0, w, TILE):
            lo, hi = tx * 4, min(tx + TILE, w) * 4
            for y in rows:
                o = y * stride
                if a[o + lo:o + hi] != b[o + lo:o + hi]:
                    if x0 is None or tx < x0:
                        x0 = tx
                    if y0 is None:
                        y0 = ty
                    x1 = max(x1, min(tx + TILE, w))
                    y1 = max(y1, min(ty + TILE, h))
                    break
    if x0 is None:
        return None
    return x0, y0, x1 - x0, y1 - y0


def scaled_size(w: int, h: int, max_width: int) -> tuple[int, int]:
    if w <= max_width:
        return w, h
    return max_width, max(1, int(h * max_width / w))


class VncClient:
    def __init__(self, server, sock: socket.socket):
        self.server = server
        self.bridge = server.bridge
        self.sock = sock
        self.send_lock = threading.Lock()
        self.cond = threading.Condition()
        self.wanted = False       # the client asked for an update
        self.full = True          # ... of the whole screen
        self.closed = False
        self.encodings: list[int] = []
        self.bpp, self.big, self.shifts = 32, False, (16, 8, 0)
        self.maxes = (255, 255, 255)
        self.prev: bytes | None = None
        self.size = (0, 0)
        self.zlib = zlib.compressobj(1)
        self.buttons = 0
        self.touching = False

    # -- plumbing --
    def recv(self, n: int) -> bytes:
        buf = bytearray()
        while len(buf) < n:
            chunk = self.sock.recv(n - len(buf))
            if not chunk:
                raise EOFError("VNC client closed")
            buf += chunk
        return bytes(buf)

    def send(self, data: bytes) -> None:
        with self.send_lock:
            self.sock.sendall(data)

    # -- handshake --
    def handshake(self) -> bool:
        self.send(b"RFB 003.008\n")
        line = self.recv(12)
        try:
            minor = int(line[8:11])
        except ValueError:
            return False
        password = self.server.password
        kind = 2 if password else 1
        if minor >= 7:
            self.send(bytes([1, kind]))
            if self.recv(1)[0] != kind:
                return False
        else:
            self.send(struct.pack(">I", kind))
        if kind == 2:
            challenge = os.urandom(16)
            self.send(challenge)
            import hmac
            if not hmac.compare_digest(self.recv(16), vnc_auth_response(password, challenge)):
                self.send(struct.pack(">I", 1))
                if minor >= 8:
                    reason = b"Authentication failed"
                    self.send(struct.pack(">I", len(reason)) + reason)
                time.sleep(1.0)
                return False
            self.send(struct.pack(">I", 0))
        elif minor >= 8:
            self.send(struct.pack(">I", 0))
        self.recv(1)  # ClientInit: shared or not, all the same here
        w, h = self.wait_size()
        self.size = (w, h)
        name = self.server.name.encode()
        self.send(struct.pack(">HHBBBBHHHBBB3xI", w, h, 32, 24, 0, 1, 255, 255, 255, 16, 8, 0,
                              len(name)) + name)
        return True

    def wait_size(self) -> tuple[int, int]:
        b = self.bridge
        b.touch_use()
        end = time.monotonic() + 20.0
        with b.cond:
            while b.raw is None and time.monotonic() < end:
                b.cond.wait(timeout=0.5)
            if b.raw is not None:
                return scaled_size(b.width, b.height, self.server.max_width)
        return self.server.fallback_size

    # -- client to server --
    def read_loop(self) -> None:
        while True:
            kind = self.recv(1)[0]
            if kind == 0:  # SetPixelFormat
                p = self.recv(19)[3:]
                bpp, _depth, big, true, rm, gm, bm, rs, gs, bs = struct.unpack(">BBBBHHHBBB", p[:13])
                if not true or bpp not in (16, 32):
                    raise EOFError("VNC: only 16 or 32 bit true colour")
                self.bpp, self.big, self.shifts, self.maxes = bpp, bool(big), (rs, gs, bs), (rm, gm, bm)
                with self.cond:
                    self.full = True
            elif kind == 2:  # SetEncodings
                (n,) = struct.unpack(">xH", self.recv(3))
                self.encodings = list(struct.unpack(f">{n}i", self.recv(4 * n)))
            elif kind == 3:  # FramebufferUpdateRequest
                incremental, _x, _y, _w, _h = struct.unpack(">BHHHH", self.recv(9))
                with self.cond:
                    self.wanted = True
                    if not incremental:
                        self.full = True
                    self.cond.notify_all()
                with self.bridge.cond:
                    self.bridge.cond.notify_all()
            elif kind == 4:  # KeyEvent
                down, keysym = struct.unpack(">BxxI", self.recv(7))
                self.key(keysym, bool(down))
            elif kind == 5:  # PointerEvent
                mask, x, y = struct.unpack(">BHH", self.recv(5))
                self.pointer(mask, x, y)
            elif kind == 6:  # ClientCutText
                (n,) = struct.unpack(">3xI", self.recv(7))
                while n > 0:
                    n -= len(self.recv(min(n, 65536)))
            else:
                raise EOFError(f"VNC: unknown message {kind}")

    def key(self, keysym: int, down: bool) -> None:
        usage = KEYSYM_HID.get(keysym)
        if usage is None:
            return
        if self.server.ctrl_as_cmd and usage in (0xE0, 0xE4):
            usage += 3
        self.bridge.hid_key(usage, down)

    def pointer(self, mask: int, x: int, y: int) -> None:
        w, h = self.size
        fx = min(1.0, max(0.0, x / max(1, w - 1)))
        fy = min(1.0, max(0.0, y / max(1, h - 1)))
        b = self.bridge
        pressed = mask & ~self.buttons
        if b.mode == "mac":
            if pressed & 8:
                b.wheel(3.0, 0.0)
            if pressed & 16:
                b.wheel(-3.0, 0.0)
            if pressed & 32:
                b.wheel(0.0, 3.0)
            if pressed & 64:
                b.wheel(0.0, -3.0)
            held = (mask & 1) | ((mask & 4) >> 1) | ((mask & 2) << 1)  # left, right, middle
            b.pointer(held, fx, fy)
        else:
            if mask & 1:
                b.touch(1 if self.touching else 0, fx, fy)
                self.touching = True
            elif self.touching:
                b.touch(2, fx, fy)
                self.touching = False
        self.buttons = mask

    # -- server to client --
    def pixels(self, img) -> bytes:
        if self.bpp == 32:
            layout = {(16, 8, 0): "BGRX", (0, 8, 16): "RGBX"}.get(self.shifts)
            if self.big:
                layout = {(16, 8, 0): "XRGB", (0, 8, 16): "XBGR", (24, 16, 8): "RGBX",
                          (8, 16, 24): "BGRX"}.get(self.shifts)
            if layout is None or self.maxes != (255, 255, 255):
                raise EOFError("VNC: pixel layout not supported")
            return img.tobytes("raw", layout)
        if self.shifts == (11, 5, 0) and self.maxes == (31, 63, 31) and not self.big:
            return img.tobytes("raw", "BGR;16")
        raise EOFError("VNC: pixel layout not supported")

    def write_loop(self) -> None:
        from PIL import Image
        b = self.bridge
        gap = 1.0 / b.max_fps
        sent_seq = -1
        while not self.closed:
            began = time.monotonic()
            with self.cond:
                while not self.wanted and not self.closed:
                    self.cond.wait(timeout=1.0)
                if self.closed:
                    return
            b.touch_use()
            with b.cond:
                while (b.raw is None or (b.raw_seq == sent_seq and not self.full)) and not self.closed:
                    b.cond.wait(timeout=1.0)
                    if not b.connected:
                        b.last_use = time.monotonic()
                if self.closed:
                    return
                w, h, sent_seq = b.width, b.height, b.raw_seq
                frame = bytes(b.raw)
            sw, sh = scaled_size(w, h, self.server.max_width)
            if (sw, sh) != (w, h):
                frame = Image.frombuffer("RGB", (w, h), frame, "raw", "RGBX", 0, 1).resize(
                    (sw, sh), Image.Resampling.BILINEAR).tobytes("raw", "RGBX")
                w, h = sw, sh
            head = b""
            rects = 0
            if (w, h) != self.size:
                if ENC_DESKTOP_SIZE not in self.encodings:
                    raise EOFError("VNC: the screen changed size and the client cannot follow")
                head += struct.pack(">HHHHi", 0, 0, w, h, ENC_DESKTOP_SIZE)
                rects += 1
                self.size, self.prev, self.full = (w, h), None, True
            with self.cond:
                full, self.full = self.full, False
            if full or self.prev is None or len(self.prev) != len(frame):
                box = (0, 0, w, h)
            else:
                box = changed_box(frame, self.prev, w, h)
            self.prev = frame
            if box is None and not rects:
                continue  # nothing new on screen: the request stays open
            with self.cond:
                self.wanted = False
            body = b""
            if box is not None:
                x, y, bw, bh = box
                img = Image.frombuffer("RGB", (w, h), frame, "raw", "RGBX", 0, 1)
                if (bw, bh) != (w, h):
                    img = img.crop((x, y, x + bw, y + bh))
                if ENC_TIGHT in self.encodings and self.bpp == 32:
                    out = io.BytesIO()
                    img.save(out, format="JPEG", quality=b.quality)
                    jpg = out.getvalue()
                    n = len(jpg)
                    size = bytes([n & 0x7F | 0x80, (n >> 7) & 0x7F | 0x80, n >> 14]) if n > 16383 \
                        else bytes([n & 0x7F | 0x80, n >> 7]) if n > 127 else bytes([n])
                    body = struct.pack(">HHHHi", x, y, bw, bh, ENC_TIGHT) + b"\x90" + size + jpg
                elif ENC_ZLIB in self.encodings:
                    z = self.zlib.compress(self.pixels(img)) + self.zlib.flush(zlib.Z_SYNC_FLUSH)
                    body = struct.pack(">HHHHiI", x, y, bw, bh, ENC_ZLIB, len(z)) + z
                else:
                    body = struct.pack(">HHHHi", x, y, bw, bh, ENC_RAW) + self.pixels(img)
                rects += 1
            self.send(struct.pack(">BxH", 0, rects) + head + body)
            self.server.updates += 1
            left = gap - (time.monotonic() - began)
            if left > 0:
                time.sleep(left)

    def run(self) -> None:
        b = self.bridge
        counted = False
        try:
            self.sock.settimeout(30.0)
            self.sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            if not self.handshake():
                return
            self.sock.settimeout(None)
            with b.cond:
                b.streams += 1
                b.cond.notify_all()
            counted = True
            writer = threading.Thread(target=self._writer, daemon=True)
            writer.start()
            self.read_loop()
        except Exception:
            pass
        finally:
            self.closed = True
            with self.cond:
                self.cond.notify_all()
            if counted:
                with b.cond:
                    b.streams -= 1
                b.touch_use()
            try:
                self.sock.close()
            except Exception:
                pass

    def _writer(self) -> None:
        try:
            self.write_loop()
        except Exception:
            pass
        finally:
            self.closed = True
            try:
                self.sock.shutdown(socket.SHUT_RDWR)
            except Exception:
                pass


class VncServer:
    def __init__(self, bridge, host: str, port: int, name: str = "iDroid"):
        self.bridge = bridge
        self.name = name
        self.password = os.environ.get("IDROID_VNC_PASSWORD", "")
        self.ctrl_as_cmd = os.environ.get("IDROID_VNC_CTRL_CMD", "0") == "1"
        self.fallback_size = (1280, 720) if bridge.mode == "mac" else (720, 1280)
        # A wider screen is scaled down to this, as the web page's picture is (a phone's 1170
        # pixels to 720: 2.6 times fewer to compare, encode, send and for the client to draw).
        try:
            self.max_width = min(8192, max(160, int(os.environ.get("IDROID_VNC_WIDTH", ""))))
        except ValueError:
            self.max_width = getattr(bridge, "max_width", 1280)
        self.updates = 0
        self.listener = socket.create_server((host, port), reuse_port=False)
        self.port = self.listener.getsockname()[1]

    def start(self) -> None:
        threading.Thread(target=self._accept, daemon=True).start()

    def _accept(self) -> None:
        while True:
            try:
                sock, _ = self.listener.accept()
            except OSError:
                return
            threading.Thread(target=VncClient(self, sock).run, daemon=True).start()
