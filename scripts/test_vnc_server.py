# SPDX-License-Identifier: GPL-3.0-or-later
"""Tests of docker/vnc_server.py against a small RFB client (needs Pillow)."""

import contextlib
import io
import socket
import struct
import sys
import threading
import unittest
import zlib
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "docker"))
import vnc_server  # noqa: E402

try:
    from PIL import Image
except ImportError:  # pragma: no cover
    Image = None


class Bridge:
    mode = "mac"
    max_fps = 60
    quality = 80

    def __init__(self, w=200, h=130):
        self.lock = threading.Lock()
        self.cond = threading.Condition(self.lock)
        self.width, self.height = w, h
        self.raw = bytearray(b"\x10\x20\x30\xff" * (w * h))
        self.raw_seq = 1
        self.connected = True
        self.streams = 0
        self.last_use = 0.0
        self.calls = []

    @contextlib.contextmanager
    def in_use(self, stream=False):
        self.streams += stream
        try:
            yield
        finally:
            self.streams -= stream

    def touch_use(self):
        pass

    def paint(self, x, y, rgb):
        with self.cond:
            o = (y * self.width + x) * 4
            self.raw[o:o + 3] = bytes(rgb)
            self.raw_seq += 1
            self.cond.notify_all()

    def hid_key(self, usage, down):
        self.calls.append(("hid", usage, down))

    def pointer(self, buttons, x, y):
        self.calls.append(("pointer", buttons, round(x, 2), round(y, 2)))

    def wheel(self, dy, dx):
        self.calls.append(("wheel", dy, dx))


class Client:
    def __init__(self, port, password=None):
        self.s = socket.create_connection(("127.0.0.1", port), timeout=5)
        assert self.read(12) == b"RFB 003.008\n"
        self.s.sendall(b"RFB 003.008\n")
        types = self.read(self.read(1)[0])
        kind = 2 if password is not None else 1
        assert kind in types, types
        self.s.sendall(bytes([kind]))
        if kind == 2:
            self.s.sendall(vnc_server.vnc_auth_response(password, self.read(16)))
        (self.result,) = struct.unpack(">I", self.read(4))
        if self.result:
            return
        self.s.sendall(b"\x01")
        self.w, self.h = struct.unpack(">HH", self.read(4))
        self.read(16)
        self.name = self.read(struct.unpack(">I", self.read(4))[0])
        self.z = zlib.decompressobj()

    def read(self, n):
        buf = b""
        while len(buf) < n:
            chunk = self.s.recv(n - len(buf))
            if not chunk:
                raise EOFError
            buf += chunk
        return buf

    def encodings(self, *encs):
        self.s.sendall(struct.pack(f">BxH{len(encs)}i", 2, len(encs), *encs))

    def request(self, incremental):
        self.s.sendall(struct.pack(">BBHHHH", 3, incremental, 0, 0, self.w, self.h))

    def update(self):
        kind, n = struct.unpack(">BxH", self.read(4))
        assert kind == 0
        out = []
        for _ in range(n):
            x, y, w, h, enc = struct.unpack(">HHHHi", self.read(12))
            if enc == 0:
                data = self.read(w * h * 4)
            elif enc == 6:
                data = self.z.decompress(self.read(struct.unpack(">I", self.read(4))[0]))
            elif enc == 7:
                assert self.read(1) == b"\x90"
                size = shift = 0
                while True:
                    b = self.read(1)[0]
                    if shift == 14:
                        size |= b << 14
                        break
                    size |= (b & 0x7F) << shift
                    shift += 7
                    if not b & 0x80:
                        break
                data = self.read(size)
            else:
                data = b""
            out.append((x, y, w, h, enc, data))
        return out


class Des(unittest.TestCase):
    def test_known_vector(self):
        out = vnc_server.des_encrypt_block(bytes.fromhex("133457799BBCDFF1"), bytes.fromhex("0123456789ABCDEF"))
        self.assertEqual(out.hex().upper(), "85E813540F0AB405")


class ChangedBox(unittest.TestCase):
    def test_box(self):
        w, h = 200, 130
        a = bytearray(w * h * 4)
        b = bytearray(a)
        self.assertIsNone(vnc_server.changed_box(a, b, w, h))
        b[(70 * w + 130) * 4] = 1
        self.assertEqual(vnc_server.changed_box(b, a, w, h), (128, 64, 64, 64))
        b[(129 * w + 199) * 4] = 1
        self.assertEqual(vnc_server.changed_box(b, a, w, h), (128, 64, 72, 66))


@unittest.skipIf(Image is None, "Pillow not installed")
class Server(unittest.TestCase):
    def serve(self, **env):
        import os
        for k in ("IDROID_VNC_PASSWORD", "IDROID_VNC_CTRL_CMD", "IDROID_VNC_WIDTH"):
            os.environ.pop(k, None)
        os.environ.update(env)
        bridge = Bridge()
        srv = vnc_server.VncServer(bridge, "127.0.0.1", 0)
        srv.start()
        self.addCleanup(srv.listener.close)
        return bridge, srv

    def test_zlib_full_then_changed_part(self):
        bridge, srv = self.serve()
        c = Client(srv.port)
        self.assertEqual((c.w, c.h, c.name), (200, 130, b"iDroid"))
        c.encodings(6, 0)
        c.request(0)
        ((x, y, w, h, enc, data),) = c.update()
        self.assertEqual((x, y, w, h, enc), (0, 0, 200, 130, 6))
        self.assertEqual(data[:3], b"\x30\x20\x10")  # BGRX of RGB 10 20 30
        c.request(1)
        bridge.paint(130, 70, (255, 0, 0))
        ((x, y, w, h, enc, data),) = c.update()
        self.assertEqual((x, y, w, h, enc), (128, 64, 64, 64, 6))
        o = ((70 - 64) * 64 + (130 - 128)) * 4
        self.assertEqual(data[o:o + 3], b"\x00\x00\xff")

    def test_tight_jpeg_and_raw(self):
        bridge, srv = self.serve()
        c = Client(srv.port)
        c.encodings(7, 6, 0)
        c.request(0)
        ((x, y, w, h, enc, data),) = c.update()
        self.assertEqual(enc, 7)
        self.assertEqual(Image.open(io.BytesIO(data)).size, (200, 130))
        c2 = Client(srv.port)
        c2.request(0)
        self.assertEqual(c2.update()[0][4], 0)

    def test_input(self):
        bridge, srv = self.serve(IDROID_VNC_CTRL_CMD="1")
        c = Client(srv.port)
        c.s.sendall(struct.pack(">BBxxI", 4, 1, ord("A")))
        c.s.sendall(struct.pack(">BBxxI", 4, 1, 0xFFE3))
        c.s.sendall(struct.pack(">BBHH", 5, 4, 199, 0))
        c.s.sendall(struct.pack(">BBHH", 5, 8, 0, 129))
        c.request(0)
        c.update()
        self.assertEqual(bridge.calls, [("hid", 0x04, True), ("hid", 0xE3, True),
                                        ("pointer", 2, 1.0, 0.0), ("wheel", 3.0, 0.0),
                                        ("pointer", 0, 0.0, 1.0)])

    def test_scaled_down(self):
        bridge, srv = self.serve(IDROID_VNC_WIDTH="160")
        c = Client(srv.port)
        self.assertEqual((c.w, c.h), (160, 104))
        c.encodings(6, 0)
        c.request(0)
        ((x, y, w, h, enc, data),) = c.update()
        self.assertEqual((x, y, w, h, len(data)), (0, 0, 160, 104, 160 * 104 * 4))
        c.s.sendall(struct.pack(">BBHH", 5, 1, 159, 103))
        c.request(0)
        c.update()
        self.assertEqual(bridge.calls, [("pointer", 1, 1.0, 1.0)])

    def test_password(self):
        bridge, srv = self.serve(IDROID_VNC_PASSWORD="secret12345")
        self.assertEqual(Client(srv.port, "secret12").result, 0)
        self.assertEqual(Client(srv.port, "wrong").result, 1)
        with self.assertRaises(AssertionError):
            Client(srv.port)


if __name__ == "__main__":
    unittest.main()
