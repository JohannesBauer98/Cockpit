"""Combined verification must build current products before executing or packaging them."""
import importlib.util
import io
import os
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location('verify_mac', Path(__file__).with_name('verify-mac.py'))
verify = importlib.util.module_from_spec(spec)
spec.loader.exec_module(verify)


class CombinedBuildTests(unittest.TestCase):
    def setUp(self):
        self.calls = []
        self.directory = Path('/built/current/debug')
        for name, replacement in [
            ('validate_inputs', lambda **kw: self.calls.append(('validate', kw))),
            ('macos_sdk', lambda: Path('/SDK')),
            ('run_native_checks', lambda *args: self.calls.append(('native', args))),
            ('run_view_checks', lambda *args: self.calls.append(('views', args))),
        ]:
            mock = patch.object(verify, name, replacement)
            mock.start()
            self.addCleanup(mock.stop)
        for name, kwargs in [
            ('run', dict(side_effect=lambda command, **kw: self.calls.append(('command', command, kw)))),
            ('check_output', dict(return_value=str(self.directory) + '\n')),
        ]:
            mock = patch.object(verify.subprocess, name, **kwargs)
            mock.start()
            self.addCleanup(mock.stop)
        output = patch('sys.stdout', new_callable=io.StringIO)
        output.start()
        self.addCleanup(output.stop)

    def test_app_scope_never_builds_or_executes_domain_checks(self):
        verify.main(['--native-checks', 'false'])
        self.assertEqual([call[0] for call in self.calls], ['validate', 'command', 'views', 'command'])
        self.assertFalse(self.calls[0][1]['native'])
        self.assertEqual(self.calls[1][1][-2:], ['--target', 'MacAppBuild'])
        self.assertEqual(self.calls[2][1][0], self.directory)
        self.assertIn('--prebuilt', self.calls[-1][1])

    def test_full_scope_builds_once_and_cannot_inherit_test_filters(self):
        inherited = {key: 'unexpected' for key in (
            'PP_CHECK_MODULES', 'PP_CHECK_SUITES', 'PP_VIEW_SUITES', 'COCKPIT_OPTIMIZED_PRODUCTS')}
        with patch.dict(os.environ, inherited):
            verify.main([])
        self.assertEqual([call[0] for call in self.calls],
                         ['validate', 'command', 'native', 'views', 'command'])
        self.assertEqual(self.calls[1][1][-2:], ['--target', 'MacVerificationBuild'])
        environment = self.calls[1][2]['env']
        self.assertFalse(set(inherited) & set(environment))
        self.assertEqual(environment['PP_LOCAL_OAUTH_CHECK'], '1')
        self.assertEqual(self.calls[0][1]['environment'], environment)
        for call in self.calls[2:4]:
            self.assertEqual(call[1], (self.directory, environment))

    def test_failed_build_does_not_execute_cached_binaries(self):
        with patch.object(verify.subprocess, 'run', side_effect=subprocess.CalledProcessError(1, 'build')):
            with self.assertRaises(subprocess.CalledProcessError):
                verify.main([])
        self.assertEqual([call[0] for call in self.calls], ['validate'])

    def test_failed_checks_do_not_package_the_app(self):
        for method in ('run_native_checks', 'run_view_checks'):
            self.calls.clear()
            with self.subTest(method=method), patch.object(verify, method,
                    side_effect=subprocess.CalledProcessError(1, 'checks')):
                with self.assertRaises(subprocess.CalledProcessError):
                    verify.main([])
            commands = [call[1] for call in self.calls if call[0] == 'command']
            self.assertEqual(len(commands), 1)
            self.assertNotIn('--prebuilt', commands[0])

    def test_invalid_scope_cannot_turn_missing_plan_output_into_a_skip(self):
        with patch('sys.stderr', new_callable=io.StringIO), self.assertRaises(SystemExit):
            verify.main(['--native-checks', ''])
        self.assertEqual(self.calls, [])


if __name__ == '__main__':
    unittest.main()
