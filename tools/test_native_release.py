from pathlib import Path
from contextlib import redirect_stderr, redirect_stdout
import importlib.util
import io
import plistlib
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile
from unittest.mock import patch

import native_icon
import native_release as release

spec = importlib.util.spec_from_file_location('build_dmg', Path(__file__).with_name('build-dmg.py'))
build_dmg = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build_dmg)


class DiskImageTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.script = self.root / 'tools/build-dmg.py'
        self.script.parent.mkdir()
        self.first_launch = self.root / 'docs/macos-first-launch.txt'
        self.first_launch.parent.mkdir()
        shutil.copy2(Path(__file__).resolve().parents[1] / 'docs/macos-first-launch.txt',
                     self.first_launch)
        self.staged_text = {}
        self.commands = []

    def build(self, arguments=(), version='0.4.2', architectures='arm64', fail_verify=False):
        def run(command, **kwargs):
            self.commands.append(command)
            if command[0] == sys.executable:
                app = Path(command[command.index('--output') + 1])
                (app / 'Contents').mkdir(parents=True)
                with (app / 'Contents/Info.plist').open('wb') as handle:
                    plistlib.dump({'CFBundleShortVersionString': version,
                                   'LSMinimumSystemVersion': '14.0',
                                   'CFBundleExecutable': 'Cockpit'}, handle)
            elif command[:2] == ['hdiutil', 'create']:
                staging = Path(command[command.index('-srcfolder') + 1])
                self.staged_text = {path.name: path.read_text(encoding='utf-8')
                                    for path in staging.glob('*.txt')}
                Path(command[-1]).write_bytes(b'verified image')
            elif command[:2] == ['hdiutil', 'verify'] and fail_verify:
                raise subprocess.CalledProcessError(1, command)

        with patch.object(build_dmg, '__file__', str(self.script)), \
                patch.object(sys, 'argv', [str(self.script), *map(str, arguments)]), \
                patch.object(build_dmg.subprocess, 'run', side_effect=run), \
                patch.object(build_dmg.subprocess, 'check_output', return_value=architectures), \
                redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            build_dmg.main()

    def test_default_name_uses_built_version_and_executable_architecture(self):
        for architectures, suffix in [('arm64', 'arm64'), ('x86_64', 'x86_64'),
                                      ('x86_64 arm64', 'universal')]:
            with self.subTest(architectures=architectures):
                self.build(version='9.8.7', architectures=architectures)
                image = self.root / f'dist/Cockpit-9.8.7-macOS-{suffix}.dmg'
                self.assertEqual(image.read_bytes(), b'verified image')

    def test_explicit_canonical_path_and_tag_version_are_supported(self):
        image = self.root / 'custom/Cockpit-1.2.3-macOS-arm64.dmg'
        self.build([image, '--version', '1.2.3'], version='1.2.3')
        self.assertTrue(image.is_file())
        self.assertEqual(self.commands[0][-2:], ['--version', '1.2.3'])

    def test_prebuilt_release_is_packaged_without_a_second_build(self):
        self.build(['--version', '1.2.3', '--prebuilt'], version='1.2.3')
        self.assertEqual(self.commands[0][-3:], ['--version', '1.2.3', '--prebuilt'])
        self.commands.clear()
        self.build(['--version', '1.2.4'], version='1.2.4')
        app_builds = [command for command in self.commands if command[0] == sys.executable]
        self.assertEqual(len(app_builds), 1)
        self.assertNotIn('--prebuilt', app_builds[0])

    def test_image_includes_first_launch_instructions_beside_the_app(self):
        self.build()
        self.assertEqual(self.staged_text['macOS First Launch.txt'],
                         self.first_launch.read_text(encoding='utf-8'))
        self.assertIn('macOS First Launch.txt', self.staged_text['Start Here.txt'])

    def test_misleading_names_and_tag_version_mismatches_are_rejected(self):
        for name in ('Cockpit-macOS-arm64.dmg', 'Cockpit-0.4.1-macOS-arm64.dmg',
                     'Cockpit-0.4.2-macOS-x86_64.dmg'):
            with self.subTest(name=name), self.assertRaises(SystemExit) as error:
                self.build([self.root / name])
            self.assertEqual(error.exception.code, 2)
        with self.assertRaises(SystemExit):
            self.build(['--version', '0.4.3'])
        self.assertFalse(any(command[0] == 'hdiutil' for command in self.commands))

    def test_existing_default_and_explicit_paths_are_preserved(self):
        image = self.root / 'dist/Cockpit-0.4.2-macOS-arm64.dmg'
        image.parent.mkdir()
        image.write_bytes(b'previous release')
        for arguments in ([], [image]):
            with self.subTest(arguments=arguments), self.assertRaises(SystemExit):
                self.build(arguments)
            self.assertEqual(image.read_bytes(), b'previous release')
        image.unlink()
        image.symlink_to(self.root / 'missing')
        with self.assertRaises(SystemExit):
            self.build()
        self.assertTrue(image.is_symlink())

    def test_unverified_image_is_never_published(self):
        with self.assertRaises(subprocess.CalledProcessError):
            self.build(fail_verify=True)
        self.assertFalse(list((self.root / 'dist').glob('*.dmg')))
        self.assertFalse(list((self.root / 'dist').glob('.cockpit-dmg-*')))

    def test_unsupported_metadata_is_rejected(self):
        for version, architectures in [('v0.4.2', ['arm64']), ('0.4.2', []),
                                       ('0.4.2', ['arm64', 'unknown'])]:
            with self.subTest(version=version, architectures=architectures), self.assertRaises(ValueError):
                build_dmg.disk_image_name(version, architectures)


class SourceArchiveTests(unittest.TestCase):
    def test_workflow_archives_current_layout_and_build_dependencies(self):
        root = Path(__file__).resolve().parents[1]
        workflow = (root / '.github/workflows/native.yml').read_text()
        match = re.search(r'git archive\b(?:[^\n]*\\\n)*[^\n]*', workflow)
        self.assertIsNotNone(match)
        command = shlex.split(match.group().replace('\\\n', ''))
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / 'sources.zip'
            command = [f'--output={output}' if arg.startswith('--output=') else arg
                       for arg in command]
            subprocess.run(command, cwd=root, check=True, capture_output=True)
            with zipfile.ZipFile(output) as archive:
                names = {name.removeprefix('Cockpit-Quellcode/')
                         for name in archive.namelist() if not name.endswith('/')}
                required = subprocess.check_output([
                    'git', 'ls-tree', '-rz', '--name-only', 'HEAD', '--',
                    'Package.swift', 'src', 'tests', 'tools', 'docs',
                    'LICENSE', 'NOTICE', 'README.md',
                ], cwd=root, text=True).rstrip('\0').split('\0')
                self.assertTrue(set(required).issubset(names), sorted(set(required) - names))
                self.assertEqual(archive.read('Cockpit-Quellcode/Package.swift'),
                                 subprocess.check_output(['git', 'show', 'HEAD:Package.swift'], cwd=root))
                self.assertFalse({Path(name).parts[0] for name in names}
                                 & {'.local', 'work', 'dist', '.git', 'factory'})


class ReleaseEvidenceTests(unittest.TestCase):
    def test_financial_matches_skips_and_verified_corrections_are_distinct(self):
        corpus = {'matched': 549, 'skipped': 1, 'corrected': 2, 'unsupported': 42, 'total': 594}
        result = release.summarize_pdf_corpus(corpus, 'proof')
        self.assertEqual((result['matched'], result['skipped'], result['corrected'], result['unsupported']), (549, 1, 2, 42))
        old = release.summarize_pdf_corpus({'matched': 547, 'total': 594}, 'old')
        self.assertEqual((old['skipped'], old['corrected'], old['unsupported']), (0, 0, 47))
        for update in ({'matched': 550}, {'skipped': -1}, {'corrected': True}, {'corrected': '2'},
                       {'corrected': 3}, {'unsupported': True}, {'total': 595}):
            with self.assertRaises(ValueError):
                release.summarize_pdf_corpus(dict(corpus, **update), 'invalid')

    def test_full_result_requires_consistent_nonempty_modules(self):
        log = 'Native checks passed: 20 (Core 4, IO 4, Persistence 4, Market data 4, Authentication 4, Private reference 0)'
        self.assertEqual(release.parse_native_checks(log)['total'], 20)
        for bad in (log.replace('20 (', '19 ('), log.replace('IO 4', 'IO 0'), 'Selected check modules: core\n' + log, log + '\n' + log, 'Build succeeded'):
            with self.assertRaises(ValueError):
                release.parse_native_checks(bad)

    def test_successful_process_alone_is_not_test_evidence(self):
        self.assertEqual(release.parse_view_checks('131 native view and CSV checks passed.'), 131)
        with self.assertRaises(ValueError):
            release.parse_view_checks('Build complete')

    def test_fixture_and_source_changes_invalidate_run_but_private_work_is_excluded(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for name in ('src/Shared', 'src/reference', 'tools', '.local', 'work', 'dist'):
                (root / name).mkdir(parents=True)
            swift = root / 'src/Shared/App.swift'
            fixture = root / 'src/reference/test.json'
            localization = root / 'src/macOS/Resources/en.lproj/Localizable.strings'
            localization.parent.mkdir(parents=True)
            swift.write_text('old')
            fixture.write_text('{}')
            localization.write_text('"File" = "File";')
            before = release.verification_inputs(root)
            source_before = release.native_source_hash(root)
            (root / '.local/private.xml').write_text('private')
            (root / 'work/Probe.swift').write_text('temporary experiment')
            (root / 'dist/Generated.swift').write_text('build output')
            (root / 'src/reference/native-checkpoint.json').write_text('{}')
            self.assertEqual(before, release.verification_inputs(root))
            fixture.write_text('{"changed":true}')
            self.assertNotEqual(before, release.verification_inputs(root))
            self.assertEqual(source_before, release.native_source_hash(root))
            swift.write_text('new')
            self.assertNotEqual(source_before, release.native_source_hash(root))
            source_after = release.native_source_hash(root)
            localization.write_text('"File" = "Portfolio File";')
            self.assertNotEqual(source_after, release.native_source_hash(root))

    def test_root_package_and_each_source_tree_invalidate_verification(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            paths = [
                'Package.swift', 'src/Shared/Portfolio/PortfolioCore/Example.swift',
                'src/macOS/CockpitApp/Example.swift', 'src/iOS/CockpitPhoneUI/Example.swift',
                'src/CLI/main.swift', 'tests/Checks/Core/Example.swift',
                'tests/Unit/PortfolioCoreTests/Example.swift',
                'tests/macOS/ViewChecks/Example.swift',
                'tests/iOS/CockpitPhoneUITests/Example.swift',
                'tests/Support/ReferenceCases/Example.swift', 'ThirdParty/Example.swift',
            ]
            for name in paths:
                with self.subTest(path=name):
                    path = root / name
                    path.parent.mkdir(parents=True, exist_ok=True)
                    before = release.verification_inputs(root)
                    source_before = release.native_source_hash(root)
                    path.write_text('// source')
                    self.assertNotEqual(before, release.verification_inputs(root))
                    self.assertNotEqual(source_before, release.native_source_hash(root))

    def test_filtered_suites_cannot_be_release_evidence(self):
        with self.assertRaises(ValueError):
            release.parse_native_checks('Selected check suites: io.pdf.comdirect\nNative checks passed: 6 (Core 1, IO 1, Persistence 1, Market data 1, Authentication 1, Private reference 1)')
        with self.assertRaises(ValueError):
            release.parse_view_checks('Selected view check suites: imports.pdfimportreview\n9 native view and CSV checks passed.')

    def test_case_checkpoint_does_not_hash_itself(self):
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary)
            checkpoint=root/'src/reference/cases/evidence/checkpoint'
            checkpoint.mkdir(parents=True)
            before=release.verification_inputs(root)
            (checkpoint/'case.json').write_text('{}')
            (checkpoint/'native-checkpoint.json').write_text('{}')
            self.assertEqual(before,release.verification_inputs(root))
            (root/'tools').mkdir()
            (root/'tools/affected-checks.py').write_text('# verification inputs')
            self.assertNotEqual(before,release.verification_inputs(root))

    def test_symlinked_verification_input_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'src/reference').mkdir(parents=True)
            (root / 'outside').write_text('external')
            (root / 'src/reference/fixture').symlink_to(root / 'outside')
            with self.assertRaises(ValueError):
                release.verification_inputs(root)


class IconArtifactTests(unittest.TestCase):
    def test_tracked_icon_matches_its_renderer_and_generator(self):
        root = Path(__file__).resolve().parents[1]
        self.assertEqual(native_icon.verified_app_icon(root), root / native_icon.ICON_PATH)

    def test_stale_or_missing_icon_requires_explicit_regeneration(self):
        source = Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for relative in [*native_icon.INPUTS.values(), native_icon.METADATA_PATH]:
                destination = root / relative
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(source / relative, destination)
            for relative in native_icon.INPUTS.values():
                with self.subTest(path=relative):
                    path = root / relative
                    original = path.read_bytes()
                    path.write_bytes(original + b"changed")
                    with self.assertRaisesRegex(SystemExit, "python3 tools/native_icon.py"):
                        native_icon.verified_app_icon(root)
                    path.write_bytes(original)
            metadata = root / native_icon.METADATA_PATH
            original_metadata = metadata.read_bytes()
            for invalid in ("{}", "not json"):
                with self.subTest(metadata=invalid):
                    metadata.write_text(invalid)
                    with self.assertRaises(SystemExit):
                        native_icon.verified_app_icon(root)
            metadata.write_bytes(original_metadata)
            (root / native_icon.ICON_PATH).unlink()
            with self.assertRaises(SystemExit):
                native_icon.verified_app_icon(root)
            metadata.unlink()
            with self.assertRaises(SystemExit):
                native_icon.verified_app_icon(root)
