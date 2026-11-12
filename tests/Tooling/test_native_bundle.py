"""Cache reuse must detect changed inputs, damaged outputs and failed signing."""
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from tools.cockpit_tools.macos import bundle
from tools.cockpit_tools.macos.bundle import package_bundle


class BundleCacheTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.binary = self.root / 'binary'
        self.binary.write_bytes(b'executable')
        self.binary.chmod(0o755)
        self.resources = self.root / 'resources'
        self.resources.mkdir()
        (self.resources / 'en.strings').write_text('English')
        self.bundle = self.root / 'Cockpit.app'
        self.files = {'MacOS/Cockpit': self.binary, 'Resources/Translations': self.resources}
        self.cache = self.root / 'cache'
        self.info = plistlib.dumps({'CFBundleShortVersionString': '0.3.0'})

    def sign(self, command, **kwargs):
        if '--sign' in command:
            binary = Path(command[-1]) / 'Contents/MacOS/Cockpit'
            binary.write_bytes(binary.read_bytes() + b'signature')

    def package(self, info=None):
        return package_bundle(self.bundle, self.files, info or self.info, self.cache)

    def test_unchanged_signed_bundle_is_verified_without_resigning(self):
        with patch.object(bundle.subprocess, 'run', side_effect=self.sign) as run:
            self.assertTrue(self.package())
            run.reset_mock()
            self.assertFalse(self.package())
        self.assertEqual(run.call_args.args[0], ['codesign', '--verify', '--strict', str(self.bundle)])
        self.assertEqual(run.call_count, 1)

    def test_binary_metadata_resource_and_permission_changes_invalidate_cache(self):
        with patch.object(bundle.subprocess, 'run', side_effect=self.sign):
            self.package()
            self.binary.write_bytes(b'new binary')
            self.assertTrue(self.package())
            self.assertTrue(self.package(plistlib.dumps({'CFBundleShortVersionString': '0.4.0'})))
            (self.resources / 'de.strings').write_text('German')
            self.assertTrue(self.package())
            (self.resources / 'de.strings').unlink()
            self.assertTrue(self.package())
            self.assertFalse((self.bundle / 'Contents/Resources/Translations/de.strings').exists())
            self.binary.chmod(0o644)
            self.assertTrue(self.package())

    def test_damaged_output_and_missing_stamp_rebuild(self):
        with patch.object(bundle.subprocess, 'run', side_effect=self.sign):
            self.package()
            output = self.bundle / 'Contents/MacOS/Cockpit'
            output.write_bytes(b'damaged')
            self.assertTrue(self.package())
            (self.bundle / 'extra').write_text('unexpected file')
            self.assertTrue(self.package())
            self.assertFalse((self.bundle / 'extra').exists())
            next(self.cache.glob('*.json')).write_text('invalid json')
            self.assertTrue(self.package())

    def test_failed_signing_keeps_previous_app_and_does_not_cache_new_inputs(self):
        with patch.object(bundle.subprocess, 'run', side_effect=self.sign):
            self.package()
        original = (self.bundle / 'Contents/MacOS/Cockpit').read_bytes()
        self.binary.write_bytes(b'new binary')
        with patch.object(bundle.subprocess, 'run', side_effect=subprocess.CalledProcessError(1, 'codesign')):
            with self.assertRaises(subprocess.CalledProcessError):
                self.package()
        self.assertEqual((self.bundle / 'Contents/MacOS/Cockpit').read_bytes(), original)
        with patch.object(bundle.subprocess, 'run', side_effect=self.sign):
            self.assertTrue(self.package())

    def test_failed_cached_signature_is_rebuilt(self):
        with patch.object(bundle.subprocess, 'run', side_effect=self.sign):
            self.package()
        with patch.object(bundle.subprocess, 'run', side_effect=[
                subprocess.CalledProcessError(1, 'codesign'), None, None]) as run:
            self.assertTrue(self.package())
        self.assertEqual(run.call_count, 3)


if __name__ == '__main__':
    unittest.main()
