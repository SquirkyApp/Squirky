#!/usr/bin/env python3
"""One bounded native-messaging request; writes only a local PNG for Squirky."""
import base64
import binascii
import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import zlib

HOST = 'org.squirky.app.capture'
ORIGIN = 'chrome-extension://njapaknacbgjljkmnmohiegjohkkfgoo/'
MAX_MESSAGE = 56_000_000
MAX_PNG = 41_000_000
MAX_PIXELS = 64_000_000


def read_exact(stream, size):
    result = bytearray()
    while len(result) < size:
        piece = stream.read(size - len(result))
        if not piece:
            raise ValueError('Incomplete native message.')
        result.extend(piece)
    return bytes(result)


def read_message(stream):
    length = struct.unpack('=I', read_exact(stream, 4))[0]
    if not 1 <= length <= MAX_MESSAGE:
        raise ValueError('Native message exceeds the size limit.')
    message = json.loads(read_exact(stream, length))
    if not isinstance(message, dict) or message.get('version') != 1:
        raise ValueError('Unsupported capture message.')
    return message


def validate_png(data):
    if len(data) > MAX_PNG or not data.startswith(b'\x89PNG\r\n\x1a\n'):
        raise ValueError('Invalid or oversized PNG.')
    offset = 8
    image_header = None
    compressed = bytearray()
    finished = False
    while offset + 12 <= len(data):
        length = struct.unpack('>I', data[offset:offset + 4])[0]
        kind = data[offset + 4:offset + 8]
        end = offset + 12 + length
        if end > len(data):
            raise ValueError('Truncated PNG chunk.')
        payload = data[offset + 8:offset + 8 + length]
        crc = struct.unpack('>I', data[offset + 8 + length:end])[0]
        if zlib.crc32(kind + payload) & 0xffffffff != crc:
            raise ValueError('Invalid PNG checksum.')
        if image_header is None:
            if kind != b'IHDR' or length != 13:
                raise ValueError('Missing PNG header.')
            image_header = struct.unpack('>IIBBBBB', payload)
        elif kind == b'IHDR':
            raise ValueError('Duplicate PNG header.')
        elif kind == b'IDAT':
            compressed.extend(payload)
        elif kind == b'IEND':
            if length or end != len(data):
                raise ValueError('Invalid PNG end.')
            finished = True
            break
        elif not (kind[0] & 32):
            raise ValueError('Unsupported critical PNG chunk.')
        offset = end
    if not image_header or not finished or not compressed:
        raise ValueError('Incomplete PNG.')
    width, height, depth, color, compression, filtering, interlace = image_header
    if not (0 < width <= 30000 and 0 < height <= 30000 and width * height <= MAX_PIXELS):
        raise ValueError('PNG dimensions exceed the capture limit.')
    if depth != 8 or color not in (2, 6) or compression or filtering or interlace:
        raise ValueError('Unsupported PNG encoding.')
    expected = height * (1 + width * (4 if color == 6 else 3))
    decoder = zlib.decompressobj()
    decoded = decoder.decompress(compressed, expected + 1)
    if len(decoded) != expected or not decoder.eof or decoder.unused_data:
        raise ValueError('Invalid PNG pixel payload.')
    return width, height


def handle(message, open_image=True, root=None):
    encoded = message.get('png')
    if not isinstance(encoded, str) or len(encoded) > 55_000_000:
        raise ValueError('Invalid PNG payload.')
    try:
        data = base64.b64decode(encoded, validate=True)
    except (ValueError, binascii.Error):
        raise ValueError('Invalid PNG base64.') from None
    validate_png(data)
    directory = root or Path.home() / 'Library/Caches/Squirky/BrowserCaptures'
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    if directory.is_symlink() or not directory.is_dir():
        raise ValueError('Unsafe capture directory.')
    os.chmod(directory, 0o700)
    descriptor, name = tempfile.mkstemp(prefix='Squirky-page-', suffix='.png', dir=directory)
    try:
        with os.fdopen(descriptor, 'wb') as image:
            image.write(data)
        if open_image:
            subprocess.run(['/usr/bin/open', '-a', '/Applications/Squirky.app', name],
                           check=True, timeout=15, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception:
        Path(name).unlink(missing_ok=True)
        raise
    return {'ok': True}


def main():
    try:
        if len(sys.argv) < 2 or sys.argv[1] != ORIGIN:
            raise ValueError('Unapproved extension origin.')
        reply = handle(read_message(sys.stdin.buffer))
    except Exception as error:
        reply = {'ok': False, 'error': str(error)[:300]}
    payload = json.dumps(reply).encode('utf-8')
    sys.stdout.buffer.write(struct.pack('=I', len(payload)) + payload)
    sys.stdout.buffer.flush()


if __name__ == '__main__':
    main()
