"""Isolated native-host tests; never opens an app or writes to the real cache."""
import base64
import hashlib
import io
import json
from pathlib import Path
import struct
import tempfile
import unittest
import zlib

import native_host as host


def chunk(kind, payload):
    return struct.pack('>I', len(payload)) + kind + payload + struct.pack('>I', zlib.crc32(kind + payload) & 0xffffffff)


def png(width=2, height=2):
    return b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 6, 0, 0, 0)) + \
        chunk(b'IDAT', zlib.compress((b'\x00' + b'\xff\x00\x00\xff' * width) * height)) + chunk(b'IEND', b'')


class HostTests(unittest.TestCase):
    def test_valid_png_private_local_file(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)/'captures'
            data = png()
            self.assertEqual(host.handle({'png':base64.b64encode(data).decode()}, open_image=False, root=root), {'ok':True})
            files = list(root.iterdir())
            self.assertEqual(len(files), 1)
            self.assertEqual(files[0].read_bytes(), data)
            self.assertEqual(files[0].stat().st_mode & 0o777, 0o600)
            self.assertEqual(root.stat().st_mode & 0o777, 0o700)

    def test_protocol(self):
        raw = json.dumps({'version':1,'png':'test'}).encode()
        self.assertEqual(host.read_message(io.BytesIO(struct.pack('=I', len(raw))+raw))['png'], 'test')
        for value in [b'', b'\x01', struct.pack('=I', host.MAX_MESSAGE+1), struct.pack('=I', 100)+b'{}',
                      struct.pack('=I', 2)+b'[]', struct.pack('=I', 2)+b'{}']:
            with self.assertRaises((ValueError, json.JSONDecodeError)):
                host.read_message(io.BytesIO(value))

    def test_bad_png(self):
        self.assertEqual(host.validate_png(png()), (2, 2))
        for value in [b'not png', png()[:-4], png()+b'junk', png().replace(b'IDAT', b'JUNK')]:
            with self.assertRaises(ValueError): host.validate_png(value)
        oversized_header = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', 30001, 1, 8, 6, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(b'bad')) + chunk(b'IEND', b'')
        with self.assertRaises(ValueError): host.validate_png(oversized_header)

    def test_decode_bounds(self):
        for message in [{'png':'@@@@'}, {'png':False}, {'png':base64.b64encode(b'junk').decode()}]:
            with self.assertRaises(ValueError): host.handle(message, open_image=False)
        bomb = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', 1, 1, 8, 6, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(b'\x00'*10000)) + chunk(b'IEND', b'')
        with self.assertRaises(ValueError): host.validate_png(bomb)

    def test_origin_matches_manifest(self):
        manifest = json.loads(Path(__file__).with_name('manifest.json').read_text())
        key = base64.b64decode(manifest['key'])
        identifier = ''.join(chr(97 + int(n,16)) for n in hashlib.sha256(key).hexdigest()[:32])
        self.assertEqual(host.ORIGIN, 'chrome-extension://'+identifier+'/')
        self.assertEqual(set(manifest['permissions']), {'activeTab', 'scripting', 'nativeMessaging'})


if __name__ == '__main__': unittest.main()
