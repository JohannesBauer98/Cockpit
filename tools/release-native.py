#!/usr/bin/env python3
"""Run every native quality gate, build the Mac app, and atomically record the verified checkpoint."""
from pathlib import Path
import argparse
import datetime
import hashlib
import json
import os
import subprocess
import sys
import uuid

from example_fixture import example_xml_path
from native_release import native_source_hash, parse_factory_tests, parse_native_checks, parse_view_checks, sha256, summarize_pdf_corpus, verification_inputs

ROOT = Path(__file__).resolve().parents[1]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--with-optional-checks', action='store_true', help='Zusätzlich ausdrücklich gesetzte PP_*-Prüfvariablen verwenden, etwa private XML-/Originalreferenzen.')
    args = parser.parse_args()
    inherited = {key: value for key, value in os.environ.items() if key.startswith('PP_')}
    if 'PP_CHECK_MODULES' in inherited:
        raise SystemExit('PP_CHECK_MODULES vor dem Release entfernen. Ein Release benötigt alle Prüfmodule.')
    environment = {key: value for key, value in os.environ.items() if not key.startswith('PP_')}
    if args.with_optional_checks:
        environment.update(inherited)
    # Protocol verification uses a local loopback server and simulated identity responses.
    environment['PP_LOCAL_OAUTH_CHECK'] = '1'
    example_override = environment.get('VERMOEGEN_EXAMPLE_XML')
    example_path = example_xml_path(example_override)
    if not example_path.is_file():
        if example_override:
            raise SystemExit('Die mit VERMOEGEN_EXAMPLE_XML gewählte Beispiel-XML fehlt.')
        raise SystemExit('Beispiel-XML fehlt. Zuerst python3 tools/prepare-example.py ausführen.')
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
            raise RuntimeError(name + ' fehlgeschlagen; kein neuer Checkpoint erstellt. Protokoll: ' + str(path))
        return log

    py = sys.executable
    run('factory', [py, 'tools/factory.py', 'check'])
    unit_tests = parse_factory_tests(run('factory-tests', [py, '-m', 'unittest', 'discover', '-s', 'factory', '-p', 'test_*.py']))
    checks = parse_native_checks(run('native-checks', [py, 'tools/check-native.py']))
    optimized = parse_native_checks(run('optimized-native-checks', [py, 'tools/check-native.py', '--configuration', 'release']))
    if optimized != checks:
        raise RuntimeError('Debug- und optimierte Gesamtsuite führen unterschiedliche Prüfumfänge aus.')
    views = parse_view_checks(run('view-checks', [py, 'native/UITests/check.py']))
    run('release-build', [py, 'tools/build-native.py'])
    run('signature', ['codesign', '--verify', '--strict', 'dist/Vermoegen.app'])
    if before != verification_inputs(ROOT) or source_hash != native_source_hash(ROOT):
        raise RuntimeError('Quellcode, Prüffälle oder Referenzen haben sich während des Laufs geändert. Kein neuer Checkpoint erstellt; mit stabilem Stand erneut starten.')
    if sha256(example_path) != example_hash:
        raise RuntimeError('Die Beispiel-XML hat sich während des Laufs geändert. Kein Checkpoint erstellt.')
    if private_path and sha256(private_path) != private_hash:
        raise RuntimeError('Die private Eingabedatei hat sich während des Laufs geändert. Kein Checkpoint erstellt.')
    if optional_hashes != {key: sha256(path) for key, path in optional_files.items()}:
        raise RuntimeError('Eine optionale Prüfdatei hat sich während des Laufs geändert. Kein Checkpoint erstellt.')
    checkpoint_path = ROOT / 'reference/native-checkpoint.json'
    prior = json.loads(checkpoint_path.read_text()) if checkpoint_path.exists() else {}
    checkpoint = {
        'checkedAt': datetime.datetime.now(datetime.timezone.utc).isoformat(),
        'runId': run_id, 'target': 'native macOS Swift/SwiftUI', 'baseline': 'Portfolio Performance 0.90.0',
        'fullParity': False, 'sourceTreeSha256': source_hash,
        'sourceTreeHashAlgorithm': 'SHA256 of sorted native Swift/modulemap/shim paths, NUL, bytes, NUL; hidden directories excluded',
        'releaseBinarySha256': sha256(ROOT / 'dist/Vermoegen.app/Contents/MacOS/Vermoegen'),
        'releaseBuild': 'passed', 'adHocSignatureVerification': 'passed',
        'nativeChecks': checks, 'nativeViewAssertions': views,
        'optimizedNativeChecks': optimized,
        'factoryChecks': 'passed', 'factoryUnitTests': unit_tests,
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
            raise RuntimeError('Der ausgeführte PDF-Korpus enthält Abweichungen.')
        if datetime.datetime.fromisoformat(corpus['checkedAt'].replace('Z', '+00:00')) < started.replace(microsecond=0):
            raise RuntimeError('Der PDF-Korpusbericht wurde nicht in diesem Lauf erneuert.')
        checkpoint['pdfOriginalCorpus'] = summarize_pdf_corpus(corpus, sha256(corpus_path))
    elif prior.get('pdfOriginalCorpus'):
        checkpoint['historicalPDFCorpus'] = prior['pdfOriginalCorpus']
    temporary = checkpoint_path.with_suffix('.json.tmp')
    temporary.write_text(json.dumps(checkpoint, ensure_ascii=False, indent=2) + '\n')
    os.replace(temporary, checkpoint_path)
    print(f"Release geprüft: {checks['total']} native Prüfungen, {views} Ansichtsprüfungen; {checkpoint_path}")
    print('Danach den geprüften Stand lokal committen und tools/package-native.py mit einem neuen Ausgabeordner ausführen.')


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        raise SystemExit(str(error))
