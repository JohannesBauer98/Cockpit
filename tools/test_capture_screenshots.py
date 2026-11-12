"""Corrupt and blank screenshot regressions, without AppKit."""
import importlib.util
from pathlib import Path
import struct
import unittest
import zlib

spec = importlib.util.spec_from_file_location('capture', Path(__file__).with_name('capture-screenshots.py'))
capture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(capture)

def png(uniform=False, compression=6, blue=120):
    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
    row = bytes([12,12,12] * 800) if uniform else bytes(c for i in range(800) for c in (i%256, i//4%256, blue))
    pixels = (b'\0' + row) * 500
    return b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB',800,500,8,2,0,0,0)) + chunk(b'IDAT',zlib.compress(pixels, compression)) + chunk(b'IEND',b'')


class ScreenshotTests(unittest.TestCase):
    def test_real_png_pixels_are_decoded_and_blank_images_fail(self):
        self.assertEqual(capture.png_info(png())[:2], (800, 500))
        with self.assertRaisesRegex(ValueError,'uniform'):
            capture.png_info(png(uniform=True))

    def test_pixel_hash_ignores_compression_but_detects_changed_pixels(self):
        original = png()
        reencoded = png(compression=1)
        self.assertNotEqual(original, reencoded)
        self.assertEqual(capture.png_info(original), capture.png_info(reencoded))
        self.assertNotEqual(capture.png_info(original), capture.png_info(png(blue=121)))

    def test_truncation_and_corruption_fail(self):
        data=png()
        for broken in [data[:-12],data[:50]+b'x'+data[51:],b'not a PNG']:
            with self.assertRaises(ValueError):
                capture.png_info(broken)
