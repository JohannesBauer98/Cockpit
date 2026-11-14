"""Development commands must preserve check scope and isolated launch behavior."""
from pathlib import Path
import io
import json
import os
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from tools.cockpit_tools import development as dev


class DevelopmentTests(unittest.TestCase):
    def setUp(self):
        for stream in ('stdout', 'stderr'):
            capture = patch('sys.' + stream, new_callable=io.StringIO)
            capture.start()
            self.addCleanup(capture.stop)

    def test_check_scope_does_not_build_the_app(self):
        with patch.object(dev.subprocess, 'run') as run:
            dev.run(['check', '--modules', 'io,persistence', '--views'])
        self.assertEqual([call.args[0][1] for call in run.call_args_list],
                         ['tools/check-native.py', 'tests/macOS/ViewChecks/check.py'])
        self.assertEqual(run.call_args_list[0].kwargs['env']['PP_CHECK_MODULES'], 'io,persistence')

    def test_source_inspection_never_enters_build_or_test_steps(self):
        with patch('tools.cockpit_tools.verification.source_inspection.main') as inspect, \
                patch.object(dev, 'run_step') as step, \
                patch.object(dev, 'affected_plan') as plan:
            dev.run(['inspect'])
        inspect.assert_called_once_with()
        step.assert_not_called()
        plan.assert_not_called()

    def test_tooling_only_and_default_native_checks(self):
        with patch.object(dev.subprocess, 'run') as run:
            dev.run(['check', '--tooling'])
        self.assertEqual(run.call_count, 1)
        self.assertIn('test_*.py', run.call_args.args[0])
        with patch.object(dev.subprocess, 'run') as run:
            dev.run(['check'])
        self.assertEqual(run.call_args.args[0][1:], ['tools/check-native.py'])

    def test_verify_cannot_inherit_a_partial_suite_and_uses_debug(self):
        with patch.dict(os.environ, {'PP_CHECK_MODULES': 'core', 'PP_CHECK_SUITES': 'core.small', 'PP_VIEW_SUITES': 'view.small'}), patch.object(dev.subprocess, 'run') as run:
            dev.run(['verify', '--platform', 'macos'])
        self.assertEqual(run.call_count, 2)
        for call in run.call_args_list:
            for selector in ('PP_CHECK_MODULES', 'PP_CHECK_SUITES', 'PP_VIEW_SUITES'):
                self.assertNotIn(selector, call.kwargs['env'])
            self.assertEqual(call.kwargs['env']['PP_LOCAL_OAUTH_CHECK'], '1')
        build = run.call_args_list[-1].args[0]
        self.assertEqual(build[1:4], ['tools/verify-mac.py', '--native-checks', 'true'])
        self.assertEqual(Path(build[-1]), dev.APP)
        self.assertNotIn('dist', dev.APP.parts)

    def test_failure_stops_verification_before_app_build(self):
        with patch.object(dev.subprocess, 'run', side_effect=subprocess.CalledProcessError(7, 'checks')) as run:
            with self.assertRaises(subprocess.CalledProcessError):
                dev.run(['verify', '--platform', 'macos'])
        self.assertEqual(run.call_count, 1)

    def test_iphone_only_does_not_build_or_launch_mac_even_with_open(self):
        with patch.object(dev, 'run_step') as step:
            dev.run(['verify', '--open', 'src/iOS/CockpitPhoneUI/Features/Securities/PhoneHoldings.swift'])
        commands = [call.args[1][1:] for call in step.call_args_list]
        self.assertEqual([command[0] for command in commands], ['-m', 'tools/test-phone.py', 'tools/build-phone.py'])
        self.assertEqual(commands[1][:-1], ['tools/test-phone.py', '--create', '--selection-json'])
        self.assertIn('testHoldingsSearchAndReportSettings', json.loads(commands[1][-1]))
        self.assertEqual(commands[2], ['tools/build-phone.py', '--sdk', 'iphoneos'])

    def test_explicit_iphone_verification_runs_the_full_suite(self):
        with patch.object(dev, 'run_step') as step:
            dev.run(['verify', '--platform', 'iphone'])
        simulator = step.call_args_list[1].args[1][1:]
        self.assertEqual(simulator, ['tools/test-phone.py', '--create', '--selection-json', 'null'])

    def test_affected_full_phone_selection_reports_the_reason_and_passes_null(self):
        path = 'src/iOS/CockpitPhoneUI/AppShell/PhoneModel.swift'
        with patch.object(dev, 'run_step') as step:
            dev.run(['verify', path])
        simulator = step.call_args_list[1].args[1][1:]
        self.assertEqual(simulator, ['tools/test-phone.py', '--create', '--selection-json', 'null'])
        output = dev.sys.stdout.getvalue()
        self.assertIn('iPhone UI selection: full suite.', output)
        self.assertIn(f'{json.dumps(path)}: No workflow mapping', output)

    def test_mac_only_does_not_verify_iphone_or_launch_by_default(self):
        with patch.object(dev, 'run_step') as step:
            dev.run(['verify', 'src/macOS/CockpitApp/AppShell/AppShell.swift'])
        self.assertEqual([call.args[1][1] for call in step.call_args_list],
                         ['-m', 'tools/verify-mac.py'])
        self.assertEqual(step.call_args_list[-1].args[1][2:4], ['--native-checks', 'false'])

    def test_shared_change_verifies_both_with_an_optional_isolated_mac_launch(self):
        path = 'src/Shared/App/AppSession/DocumentSession.swift'
        plan = dev.affected_plan(None, [path])
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            with patch.object(dev, 'ROOT', root), patch.object(dev, 'affected_plan', return_value=plan), \
                    patch.object(dev, 'run_step') as step, patch.object(dev, 'run_smoke') as smoke:
                dev.run(['verify', '--open', path])
            commands = [call.args[1] for call in step.call_args_list]
            self.assertEqual([cmd[1] for cmd in commands], [
                '-m', 'tools/verify-mac.py', 'tools/test-phone.py', 'tools/build-phone.py'])
            smoke.assert_called_once()
            data = smoke.call_args.args[0]
            self.assertTrue(data.is_dir())
            self.assertEqual(data.parent, root / '.local')

    def test_managed_smoke_requests_quit_even_on_interrupt(self):
        for interrupted in (False, True):
            with self.subTest(interrupted=interrupted), patch.object(dev.subprocess, 'Popen') as popen, \
                    patch.object(dev.sys, 'stdin', io.StringIO('\n')), patch.object(dev.select, 'select') as ready:
                app = popen.return_value
                app.poll.return_value = None
                app.wait.return_value = 0
                ready.return_value = ([dev.sys.stdin], [], [])
                if interrupted:
                    ready.side_effect = KeyboardInterrupt
                    with self.assertRaises(KeyboardInterrupt):
                        dev.run_smoke(Path('/isolated'), {})
                else:
                    dev.run_smoke(Path('/isolated'), {})
                self.assertEqual(popen.call_args.kwargs['env']['COCKPIT_DATA_DIR'], '/isolated')
                app.stdin.close.assert_called_once()
                app.wait.assert_called_once()
                app.terminate.assert_not_called()

    def test_launch_creates_fresh_local_directories_and_can_reuse_one(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary).resolve()
            with patch.object(dev, 'ROOT', root), patch.object(dev, 'APP', root / '.local/dev/Cockpit.app'), \
                    patch.object(dev.subprocess, 'run') as run:
                dev.run(['open'])
                first = run.call_args.args[0]
                dev.run(['open'])
                second = run.call_args.args[0]
                self.assertNotEqual(first[3], second[3])
                data = Path(first[3].split('=', 1)[1])
                self.assertTrue(data.is_dir())
                self.assertEqual(data.parent, root / '.local')
                dev.run(['open', '--data-directory', str(data)])
                self.assertEqual(run.call_args.args[0], first)
                with self.assertRaises(SystemExit):
                    dev.run(['open', '--data-directory', str(root / 'live')])

    def test_invalid_modules_are_rejected_before_execution(self):
        for value in ('', 'io,', 'unknown'):
            with patch.object(dev.subprocess, 'run') as run, self.assertRaises(SystemExit):
                dev.run(['check', '--modules', value])
            run.assert_not_called()

    def test_affected_check_runs_full_mac_suites_when_in_scope(self):
        for mac in (True, False):
            with self.subTest(mac=mac), \
                    patch.dict(os.environ, {'PP_CHECK_MODULES': 'core', 'PP_VIEW_SUITES': 'view.small'}), \
                    patch.object(dev.subprocess, 'check_output', return_value=json.dumps({'macos': mac, 'macos_native': mac})) as plan, \
                    patch.object(dev.subprocess, 'run') as run:
                dev.run(['check', '--affected', '--base', 'origin/main'])
                self.assertEqual(plan.call_args.args[0][-2:], ['--base', 'origin/main'])
                expected = ['tools/check-native.py', 'tests/macOS/ViewChecks/check.py', '-m'] if mac else ['-m']
                self.assertEqual([call.args[0][1] for call in run.call_args_list], expected)
                for call in run.call_args_list:
                    self.assertNotIn('PP_VIEW_SUITES', call.kwargs['env'])
                    self.assertNotIn('PP_CHECK_MODULES', call.kwargs['env'])

    def test_failed_affected_planning_cannot_silently_skip_verification(self):
        with patch.object(dev.subprocess, 'check_output', side_effect=subprocess.CalledProcessError(1, 'planner')), \
                patch.object(dev.subprocess, 'run') as run:
            with self.assertRaises(subprocess.CalledProcessError):
                dev.run(['check', '--affected'])
        run.assert_not_called()


if __name__ == '__main__':
    unittest.main()
