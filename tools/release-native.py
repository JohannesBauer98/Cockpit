#!/usr/bin/env python3
"""Run every native quality gate, build the Mac app, and atomically record the verified checkpoint."""
from pathlib import Path
from reference_cases import ReferenceCase
import argparse
import datetime
import hashlib
import json
import os
import plistlib
import subprocess
import sys
import uuid

from oracle.upstream import VERSION as PP_VERSION
from example_fixture import example_xml_path
from native_release import native_source_hash, parse_native_checks, parse_view_checks, sha256, summarize_pdf_corpus, verification_inputs

ROOT = Path(__file__).resolve().parents[1]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--with-optional-checks', action='store_true', help='Use explicitly configured PP_* checks, such as private XML and original reference comparisons.')
    args = parser.parse_args()
    inherited = {key: value for key, value in os.environ.items() if key.startswith('PP_')}
    if 'PP_CHECK_MODULES' in inherited:
        raise SystemExit('Unset PP_CHECK_MODULES before building a release. A release requires the full suite.')
    environment = {key: value for key, value in os.environ.items() if not key.startswith('PP_')}
    if args.with_optional_checks:
        environment.update(inherited)
    # Protocol verification uses a local loopback server and simulated identity responses.
    environment['PP_LOCAL_OAUTH_CHECK'] = '1'
    example_override = environment.get('COCKPIT_EXAMPLE_XML') or environment.get('VERMOEGEN_EXAMPLE_XML')
    example_path = example_xml_path(example_override)
    if not example_path.is_file():
        if example_override:
            raise SystemExit('The selected example XML is missing (COCKPIT_EXAMPLE_XML or VERMOEGEN_EXAMPLE_XML).')
        raise SystemExit('Example XML is missing: src/reference/synthetic.xml.')
    example_hash = sha256(example_path)
    started = datetime.datetime.now(datetime.timezone.utc)
    run_id = started.strftime('%Y%m%dT%H%M%SZ') + '-' + uuid.uuid4().hex[:8]
    log_directory = ROOT / '.local' / 'releases' / run_id
    log_directory.mkdir(parents=True)
    before = verification_inputs(ROOT)
    source_hash = native_source_hash(ROOT)
    private_path = Path(environment['PP_EXAMPLE_FILE']) if environment.get('PP_EXAMPLE_FILE') else None
    private_hash = sha256(private_path) if private_path else None
    optional_files = {
        key: Path(value) for key, value in environment.items()
        if key.startswith('PP_') and Path(value).is_file()
    }
    optional_hashes = {key: sha256(path) for key, path in optional_files.items()}
    logs = {}

    def run(name: str, command: list[str]) -> str:
        print(name + ' …', flush=True)
        path = log_directory / (name + '.log')
        with path.open('w') as handle:
            result = subprocess.run(command, cwd=ROOT, env=environment, stdout=handle, stderr=subprocess.STDOUT)
        log = path.read_text()
        logs[name] = {'path': str(path.relative_to(ROOT)), 'sha256': sha256(path), 'exitCode': result.returncode}
        if result.returncode:
            print('\n'.join(log.splitlines()[-35:]), file=sys.stderr)
            raise RuntimeError(f"{name} failed before the checkpoint could be updated. See {path}.")
        return log

    py = sys.executable
    run('release-tool-tests', [py, '-m', 'unittest', 'discover', '-s', 'tools', '-p', 'test_native_release.py'])
    checks = parse_native_checks(run('native-checks', [py, 'tools/check-native.py']))
    optimized = parse_native_checks(run('optimized-native-checks', [py, 'tools/check-native.py', '--configuration', 'release']))
    if optimized != checks:
        raise RuntimeError('Debug and optimized runs covered different checks.')
    views = parse_view_checks(run('view-checks', [py, 'tests/macOS/ViewChecks/check.py']))
    run('release-build', [py, 'tools/build-native.py'])
    run('signature', ['codesign', '--verify', '--strict', 'dist/Cockpit.app'])
    bundle_contents = ROOT / 'dist/Cockpit.app/Contents'
    plist_path = bundle_contents / 'Info.plist'
    bundle_info = plistlib.loads(plist_path.read_bytes())
    if before != verification_inputs(ROOT) or source_hash != native_source_hash(ROOT):
        raise RuntimeError('Source, checks, or references changed during verification. Rerun verification from a stable workspace.')
    if sha256(example_path) != example_hash:
        raise RuntimeError('The example XML changed during verification.')
    if private_path and sha256(private_path) != private_hash:
        raise RuntimeError('The private input changed during verification.')
    if optional_hashes != {key: sha256(path) for key, path in optional_files.items()}:
        raise RuntimeError('An optional input changed during verification.')
    checkpoint_path = ReferenceCase('evidence/checkpoint').file('metadata/native-checkpoint.json')
    prior = json.loads(checkpoint_path.read_text()) if checkpoint_path.exists() else {}
    checkpoint = {
        'checkedAt': datetime.datetime.now(datetime.timezone.utc).isoformat(),
        'runId': run_id, 'target': 'native macOS Swift/SwiftUI', 'baseline': f'Portfolio Performance {PP_VERSION}',
        'fullParity': False, 'sourceTreeSha256': source_hash,
        'sourceTreeHashAlgorithm': 'SHA256 of sorted native Swift/modulemap/shim and resource paths, NUL, bytes, NUL; hidden directories excluded',
        'appVersion': bundle_info['CFBundleShortVersionString'],
        'appBuildNumber': bundle_info['CFBundleVersion'],
        'releaseBinarySha256': sha256(bundle_contents / 'MacOS/Cockpit'),
        'releaseInfoPlistSha256': sha256(plist_path),
        'releaseBuild': 'passed', 'adHocSignatureVerification': 'passed',
        'nativeChecks': checks, 'nativeViewAssertions': views,
        'optimizedNativeChecks': optimized,
        'optionalChecksEnabled': sorted(key for key in environment if key.startswith('PP_')),
        'logs': logs,
        'verificationInputsSha256': hashlib.sha256(json.dumps(before, sort_keys=True).encode()).hexdigest(),
        'exampleXmlSha256': example_hash,
        'optionalInputSha256': optional_hashes,
        'limitations': prior.get('limitations', [
            'Full product parity is not established.',
            'Interactive app appearance and workflows remain unverified.',
            'Real user login and Keychain flow remain unverified.',
        ]),
        'evidenceScope': 'Counts and build hashes describe this run. Linked reference files and historical live checks retain their own execution dates; they are not new live tests.',
    }
    for key, value in prior.items():
        if key.endswith('Evidence') or key in ('dashboardCatalog', 'reportScopes', 'nativeSecurityInteractions'):
            checkpoint[key] = value
    historical = prior.get('historicalProviderChecks')
    if historical is None and ('livePublicFeeds' in prior or 'liveLatestFeeds' in prior):
        historical = {key: prior[key] for key in ('checkedAt', 'livePublicFeeds', 'liveLatestFeeds') if key in prior}
    if historical:
        checkpoint['historicalProviderChecks'] = historical
    if private_path:
        checkpoint['privateSourceUnchanged'] = True
    if environment.get('PP_PDF_CORPUS') == '1':
        corpus_path = ROOT / '.local/oracle/native-pdf-corpus.comparison.json'
        corpus = json.loads(corpus_path.read_text())
        if not corpus['passed'] or corpus['mismatches'] or corpus.get('regressions'):
            raise RuntimeError('The PDF corpus comparison found mismatches.')
        if datetime.datetime.fromisoformat(corpus['checkedAt'].replace('Z', '+00:00')) < started.replace(microsecond=0):
            raise RuntimeError('The PDF corpus report was not generated by this run.')
        checkpoint['pdfOriginalCorpus'] = summarize_pdf_corpus(corpus, sha256(corpus_path))
    elif historical_pdf := prior.get('pdfOriginalCorpus') or prior.get('historicalPDFCorpus'):
        checkpoint['historicalPDFCorpus'] = historical_pdf
    temporary = checkpoint_path.with_suffix('.json.tmp')
    temporary.write_text(json.dumps(checkpoint, ensure_ascii=False, indent=2) + '\n')
    os.replace(temporary, checkpoint_path)
    ReferenceCase("evidence/checkpoint").refresh_hashes()
    print(f"Verified release with {checks['total']} native checks and {views} view checks. Checkpoint: {checkpoint_path}")
    print('Commit the verified workspace, then run tools/package-native.py with a new output directory.')


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        raise SystemExit(str(error))
