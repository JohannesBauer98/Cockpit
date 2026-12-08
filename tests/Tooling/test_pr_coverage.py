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
    def test_shared_lines_count_once_and_either_platform_can_cover_them(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for suite, lines in [('iphone', {'1': False, '2': True}), ('macos', {'1': True, '3': False})]:
                artifact = root / f'head-{suite}'
                artifact.mkdir()
                (artifact / 'lines.json').write_text(json.dumps({
                    'revision': 'head', 'files': {'src/Shared/Value.swift': lines}}))
            merged, missing = summary.measure(root, 'head', 'head')
            self.assertEqual(summary.totals(merged), {'Swift app': [2, 3]})
            self.assertEqual(missing, ['python', 'website'])
            self.assertEqual(summary.measure(root, 'head', 'older')[0], {})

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
                new, old = next(summary.changes(base, head))
                result = summary.changed_lines(base, head, new, old, {1: True, 2: True, 3: True, 5: False})
            self.assertEqual(old, 'src/Shared/Old name.swift')
            self.assertEqual(result, {5: False})

    def test_incomplete_measurement_suppresses_percentages_and_empty_diff_is_na(self):
        report = dict(base='a'*40, head='b'*40, missing_base=[], missing_head=['iphone'],
                      base_counts={'Swift app': [8, 10]}, head_counts={'Swift app': [9, 10]}, changes=[])
        def render():
            return publisher.render(report, 'owner/project', 'https://example.com/run')
        self.assertIn('PR results missing: iphone', render())
        self.assertNotIn('90.0%', render())
        report['missing_head'] = []
        self.assertIn('no changed executable lines in scope', render())
        self.assertIn('+10.0 pp', render())
        report['changes'] = [{'file': 'tools/report sample.py', 'counts': [1, 3], 'uncovered': [7, 8]}]
        self.assertIn('33.3% · 1 of 3', render())
        self.assertIn('report%20sample.py#L7-L8', render())
