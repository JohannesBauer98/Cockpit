"""Screenshot selection and corrupt/blank render regressions, without AppKit."""
import importlib.util
import json
from pathlib import Path
from string import ascii_lowercase
import struct
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import zlib

spec = importlib.util.spec_from_file_location('capture', Path(__file__).with_name('capture-screenshots.py'))
capture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(capture)

phone_spec = importlib.util.spec_from_file_location('capture_phone', Path(__file__).with_name('capture-phone.py'))
phone = importlib.util.module_from_spec(phone_spec)
phone_spec.loader.exec_module(phone)


def png(uniform=False, compression=6, blue=120):
    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
    row = bytes([12,12,12] * 800) if uniform else bytes(c for i in range(800) for c in (i%256, i//4%256, blue))
    pixels = (b'\0' + row) * 500
    return b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB',800,500,8,2,0,0,0)) + chunk(b'IDAT',zlib.compress(pixels, compression)) + chunk(b'IEND',b'')


class ScreenshotTests(unittest.TestCase):
    def test_preflight_skips_nonvisual_changes_but_preserves_explicit_and_unknown_coverage(self):
        self.assertFalse(capture.capture_plan('', ['docs/QUICKSTART.md', 'tools/test_factory.py',
                                                   'tests/macOS/ViewChecks/PrivacyChecks.swift', 'tests/Checks/main.swift'], {})['required'])
        for paths in [[], ['src/Shared/Portfolio/PortfolioCore/Models.swift'], ['src/reference/synthetic.xml'],
                      ['tools/build-native.py'], ['tools/native_bundle.py'], ['.github/factory/scene-map.yml'], ['unknown.file']]:
            self.assertTrue(capture.capture_plan('', paths, {})['required'])
        plan = capture.capture_plan('<!-- factory:screenshots payments -->', ['README.md'], {})
        self.assertTrue(plan['required'])
        self.assertIn(('launch', 'de'), plan['selection'])
        self.assertIn(('launch', 'en'), plan['selection'])
        self.assertIn(('payments', 'en'), plan['selection'])
        self.assertTrue(capture.capture_plan('', ['custom/Scene.swift'], {'custom/*':['payments']})['required'])

    def test_merge_base_scene_detection_supports_both_layouts(self):
        with tempfile.TemporaryDirectory() as temporary:
            project = Path(temporary)
            self.assertFalse(capture.has_scene_entrypoint(project))
            for folder in ['src/macOS/CockpitApp', 'macOS/CockpitApp', 'native/macOS/CockpitApp', 'native/Sources/CockpitApp']:
                entrypoint = project / folder / 'ScreenshotScenes.swift'
                entrypoint.parent.mkdir(parents=True)
                entrypoint.touch()
                self.assertTrue(capture.has_scene_entrypoint(project))
                entrypoint.unlink()

    def test_visual_plans_route_each_app_and_cover_shared_charts(self):
        root = Path(__file__).resolve().parents[1]
        mac_map = json.loads((root / '.github/factory/scene-map.yml').read_text())
        phone_map = json.loads((root / '.github/factory/phone-scene-map.json').read_text())
        mac_path = 'src/macOS/CockpitApp/Features/Dashboards/Views/DashboardCharts.swift'
        phone_path = 'src/iOS/CockpitPhoneUI/Features/Bookings/PhoneBookings.swift'
        shared_path = 'src/Shared/App/AppCharts/Chart.swift'
        phone_tests = 'tests/iOS/CockpitPhoneUITests/CockpitPhoneUITests.swift'
        self.assertTrue(capture.capture_plan('', [mac_path], mac_map)['required'])
        self.assertEqual(phone.screenshot_plan([mac_path], phone_map), [])
        explicit = '<!-- factory:screenshots dashboard -->'
        for paths in [[phone_path], [phone_path, 'README.md']]:
            self.assertFalse(capture.capture_plan(explicit, paths, mac_map)['required'])
        self.assertIn('booking-detail', phone.screenshot_plan([phone_path], phone_map))
        mac_shared = capture.capture_plan('', [shared_path], mac_map)
        self.assertTrue(mac_shared['required'])
        self.assertIn(('dashboard', 'en'), mac_shared['selection'])
        self.assertIn('dashboards', phone.screenshot_plan([shared_path], phone_map))
        for path in ['README.md', phone_tests]:
            self.assertFalse(capture.capture_plan('', [path], mac_map)['required'])
            self.assertEqual(phone.screenshot_plan([path], phone_map), [])

    def test_broad_automatic_capture_is_bounded_and_keeps_chart_scenes(self):
        path = 'src/Shared/App/AppCharts/Chart.swift'
        others = ['extra-' + suffix for suffix in ascii_lowercase]
        mac = capture.capture_plan('', [path], {path: others + ['dashboard']})
        self.assertEqual(len(mac['selection']), capture.AUTO_SCENE_LIMIT * 2)
        self.assertIn(('launch', 'en'), mac['selection'])
        self.assertIn(('dashboard', 'de'), mac['selection'])
        explicit = capture.capture_plan('<!-- factory:screenshots extra-z@de -->', [path], {path: others})
        self.assertEqual(explicit['selection'], [('extra-z', 'de'), ('launch', 'de'), ('launch', 'en')])
        iphone = phone.screenshot_plan([path], {path: others + ['dashboards']})
        self.assertEqual(len(iphone), phone.AUTO_SCENE_LIMIT)
        self.assertIn('dashboards', iphone)
        self.assertIn('performance', iphone)

    def test_explicit_languages_and_launches(self):
        self.assertEqual(capture.select_scenes('<!-- factory:screenshots payments@de dashboard -->',[],{}),
                         [('dashboard','de'),('dashboard','en'),('launch','de'),('launch','en'),('payments','de')])

    def test_fallback_maps_multiple_scenes_and_deduplicates(self):
        selected=capture.select_scenes('', ['Feature/Detail.swift'], {'Feature/*':['securities','security-detail','securities']})
        self.assertEqual(len(selected),6)
        self.assertIn(('security-detail','en'), selected)

    def test_invalid_selection_cannot_escape_output_directory(self):
        for text in ['../../private', 'dashboard@fr','dashboard;command']:
            with self.assertRaises(ValueError):
                capture.select_scenes(f'<!-- factory:screenshots {text} -->',[],{})
        with self.assertRaises(ValueError):
            capture.select_scenes('<!-- factory:screenshots launch --><!-- factory:screenshots dashboard -->',[],{})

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

    def test_before_crash_is_not_reported_as_a_new_scene(self):
        with tempfile.TemporaryDirectory() as temporary:
            with patch('sys.argv', ['capture', '--output', temporary, '--phase', 'before', '--allow-missing-scenes']), \
                 patch.object(capture.subprocess, 'run', return_value=subprocess.CompletedProcess(['app'],7,'','crashed')):
                with self.assertRaises(subprocess.CalledProcessError):
                    capture.main()
