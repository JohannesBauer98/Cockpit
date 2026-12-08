"""Regression cases for line union, merge-base diffs, and partial PR coverage reports."""
import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

SCRIPTS = Path(__file__).resolve().parents[2] / '.github/line-coverage'


def module(name):
    spec = importlib.util.spec_from_file_location(name, SCRIPTS / f'{name}.py')
    loaded = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(loaded)
    return loaded


summary = module('summarize')
publisher = module('publish')


class CoverageReportTests(unittest.TestCase):
    def test_report_with_only_downloaded_plan(self):
        plan = {'pr': 218, 'base': 'base', 'head': 'head', 'paths': {}, 'suites': []}
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'plan.json').write_text(json.dumps(plan))
            with patch('sys.argv', ['summarize.py', 'report', directory]):
                summary.main()
            report = json.loads((root / 'report.json').read_text())
            self.assertEqual(report, {'pr': 218, 'base': 'base', 'head': 'head',
                                      'missing_head': [], 'changes': []})

    def test_shared_lines_count_once_and_either_platform_can_cover_them(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for suite, lines in [('iphone', {'1': False, '2': True}), ('macos', {'1': True, '3': False})]:
                (root / f'{suite}.json').write_text(json.dumps({
                    'revision': 'head', 'files': {'src/Shared/Value.swift': lines}}))
            merged, missing = summary.measure(root, summary.SUITES, 'head')
            self.assertEqual(summary.totals(merged), {'Swift app': [2, 3]})
            self.assertEqual(missing, ['python', 'website'])
            self.assertEqual(summary.measure(root, summary.SUITES, 'older')[0], {})

    def test_renamed_file_only_counts_added_executable_lines(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            def git(*args):
                return subprocess.check_output(['git', '-C', directory, *args], text=True)
            git('init', '-q')
            before = root / 'src/Shared/Old name.swift'
            after = before.with_name('New name.swift')
            before.parent.mkdir(parents=True)
            before.write_text('let first = 1\nlet second = 2\nlet third = 3\n')
            def commit():
                git('add', '.')
                git('-c', 'user.name=Coverage', '-c', 'user.email=test@example.com', 'commit', '-qm', 'fixture')
                return git('rev-parse', 'HEAD').strip()
            base = commit()
            before.rename(after)
            with after.open('a') as source:
                source.write('// new comment\nlet fourth = 4\n')
            head = commit()
            with patch.object(summary, 'git', git):
                scope = summary.diff_scope(base, head)
                self.assertEqual(set(scope), {'src/Shared/New name.swift'})
                result = summary.changed_lines({1: True, 2: True, 3: True, 5: False}, scope.popitem()[1])
            self.assertEqual(result, {5: False})

    def test_incomplete_measurement_suppresses_percentages_and_empty_diff_is_na(self):
        report = dict(base='a'*40, head='b'*40, missing_head=['iphone'], changes=[])
        def render():
            return publisher.render(report, 'owner/project', 'https://example.com/run')
        self.assertIn('PR results missing: iphone', render())
        self.assertNotIn('%', render())
        report['missing_head'] = []
        self.assertIn('no changed executable lines in scope', render())
        self.assertNotIn('Overall', render())
        report['changes'] = [{'file': 'tools/report sample.py', 'counts': [1, 3], 'uncovered': [7, 8]}]
        self.assertIn('33.3% · 1 of 3', render())
        self.assertIn('report%20sample.py#L7-L8', render())

    def test_pull_request_plans_only_measure_changed_production_sources(self):
        event = {'number': 218, 'pull_request': {'base': {'sha': 'base'}}}
        for paths, expected in [
            ({}, []),
            ({'src/iOS/View.swift': [(1, 2)]}, ['iphone']),
            ({'src/macOS/View.swift': None}, ['macos']),
            ({'src/Shared/Value.swift': None}, ['iphone', 'macos']),
            ({'tools/build.py': None, 'src/website/out/main.js': None}, ['python', 'website']),
        ]:
            with self.subTest(paths=paths), patch.object(summary, 'git', return_value='sha'), \
                    patch.object(summary, 'diff_scope', return_value=paths):
                self.assertEqual(summary.plan(event)['suites'], expected)

    def test_release_measures_all_suites_once_and_withholds_partial_total(self):
        with patch.object(summary, 'git', return_value='sha'), \
                patch.dict('os.environ', GITHUB_REF_NAME='v1.2.3'):
            plan = summary.plan({'ref': 'refs/tags/v1.2.3'})
        self.assertEqual(plan, {'tag': 'v1.2.3', 'head': 'sha', 'suites': list(summary.SUITES)})
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for suite in plan['suites']:
                (root / f'{suite}.json').write_text(json.dumps({
                    'revision': 'sha', 'files': {'src/Shared/Value.swift': {'1': True, '2': False}}}))
            report = summary.report_for(plan, root)
            self.assertIn('Overall line coverage: 50.0%', summary.release_summary(report))
            self.assertNotIn('changes', report)
            (root / 'iphone.json').unlink()
            incomplete = summary.release_summary(summary.report_for(plan, root))
            self.assertIn('Incomplete', incomplete)
            self.assertNotIn('%', incomplete)
