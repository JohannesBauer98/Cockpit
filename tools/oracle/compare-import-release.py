#!/usr/bin/env python3
"""Compare a candidate Portfolio Performance release with the pinned import baseline."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[2]
FIXTURES = Path('name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf')
JAVA = Path('name.abuchen.portfolio/src/name/abuchen/portfolio')
REGISTRY = JAVA / 'datatransfer/pdf/PDFImportAssistant.java'
EXTRACTOR_NAMES = {'n26bankag': 'n26', 'c24bankgmbh': 'c24'}


def sha256(file):
    return hashlib.sha256(file.read_bytes()).hexdigest()


def inventory(source):
    registry = re.findall(r'\bextractors\.add\(\s*new\s+(\w+)\s*\(', (source / REGISTRY).read_text())
    if not registry or len(registry) != len(set(registry)):
        raise ValueError('Could not read the upstream PDF registry unambiguously.')
    files = [path for adapter in ('pdf', 'csv', 'ibflex')
             for path in (source / JAVA / 'datatransfer' / adapter).rglob('*.java')]
    files.append(source / JAVA / 'model/ClientFactory.java')
    fixtures = sorted((source / FIXTURES).glob('*/*.txt'))
    if not fixtures:
        raise ValueError(f'No upstream PDF fixtures under {source / FIXTURES}.')
    return registry, {str(path.relative_to(source)): sha256(path) for path in sorted(files)}, {
        str(path.relative_to(source / FIXTURES)): sha256(path) for path in fixtures}


def changes(before, after):
    return {
        'added': sorted(after.keys() - before.keys()),
        'removed': sorted(before.keys() - after.keys()),
        'changed': sorted(key for key in before.keys() & after.keys() if before[key] != after[key]),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--baseline-source', type=Path, default=ROOT / 'work/pp-0.90.0')
    parser.add_argument('--baseline-values', type=Path, default=ROOT / '.local/oracle/native-pdf-corpus-values.json')
    parser.add_argument('--candidate-source', type=Path, required=True)
    parser.add_argument('--candidate-version', required=True)
    parser.add_argument('--candidate-commit', required=True)
    parser.add_argument('--candidate-plugins', type=Path, required=True)
    parser.add_argument('--candidate-jar-sha256', required=True)
    parser.add_argument('--bank', action='append', help='Compare only this corpus bank. Repeat for multiple banks.')
    parser.add_argument('--output', type=Path, default=ROOT / '.local/oracle/import-release-delta.json')
    args = parser.parse_args()
    if not (re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', args.candidate_version)
            and re.fullmatch(r'[a-f0-9]{40}', args.candidate_commit)
            and re.fullmatch(r'[a-f0-9]{64}', args.candidate_jar_sha256)):
        parser.error('Provide the candidate release version, full Git commit, and JAR SHA-256.')
    if (args.candidate_source / '.git').exists():
        checkout = subprocess.check_output(['git', '-C', str(args.candidate_source), 'rev-parse', 'HEAD'], text=True).strip()
        if checkout != args.candidate_commit or subprocess.check_output(
                ['git', '-C', str(args.candidate_source), 'status', '--porcelain'], text=True).strip():
            parser.error('The candidate checkout must be clean and at the supplied commit.')
    jar = args.candidate_plugins / f'name.abuchen.portfolio_{args.candidate_version}.jar'
    if not jar.is_file() or sha256(jar) != args.candidate_jar_sha256:
        parser.error('Candidate core JAR missing or SHA-256 does not match.')

    before_registry, before_source, before_fixtures = inventory(args.baseline_source)
    after_registry, after_source, after_fixtures = inventory(args.candidate_source)
    tracked = json.loads((ROOT / 'reference/native-pdf-corpus.comparison.json').read_text())
    tracked_banks = {report['bank']: report['originalProvenance'] for report in tracked['reports']}
    baseline = json.loads(args.baseline_values.read_text())
    banks = {report['bank']: report for report in baseline}
    if len(banks) != len(baseline) or banks.keys() != tracked_banks.keys():
        parser.error('Regenerate the full pinned baseline with tools/oracle/regenerate-corpus.py.')
    for bank, old in banks.items():
        prov, recorded = old['provenance'], tracked_banks[bank]
        fixtures = {entry['file']: entry['sha256'] for entry in prov['fixtures']}
        expected = {entry['file']: entry['sha256'] for entry in recorded['fixtures']}
        if (any(prov[key] != recorded[key] for key in ('version', 'sourceCommit', 'coreJarSha256'))
                or fixtures != expected or sorted(c['file'] for c in old['cases']) != sorted(expected)
                or any(before_fixtures.get(f'{bank}/{file}') != sha for file, sha in expected.items())):
            parser.error(f'Pinned baseline provenance or fixture bytes differ for {bank}.')
    selected = set(args.bank or banks)
    if selected - banks.keys():
        parser.error('Unknown baseline bank: ' + ', '.join(sorted(selected - banks.keys())))

    output = {
        'baseline': {'sourceCommit': tracked['sourceCommit'], 'coreJarSha256': baseline[0]['provenance']['coreJarSha256']},
        'candidate': {'version': args.candidate_version, 'sourceCommit': args.candidate_commit,
                      'coreJarSha256': args.candidate_jar_sha256},
        'pdfRegistry': {**changes(dict.fromkeys(before_registry), dict.fromkeys(after_registry)),
                        'orderChanged': before_registry != after_registry},
        'sourceFiles': changes(before_source, after_source),
        'upstreamPdfFixtures': changes(before_fixtures, after_fixtures),
        'comparedCases': 0, 'changedCases': [], 'bankFailures': {},
    }
    env = dict(os.environ, PP_PLUGINS=str(args.candidate_plugins.resolve()))
    for key in ('PP_PDF_SECURITY_ISIN', 'PP_PDF_SECURITY_CURRENCY'):
        env.pop(key, None)
    for bank in sorted(selected):
        previous = {case['file']: case for case in banks[bank]['cases']}
        inputs = [str((args.baseline_source / FIXTURES / bank / file).resolve()) for file in sorted(previous)]
        command = [sys.executable, str(ROOT / 'tools/oracle/run-pdf.py'), EXTRACTOR_NAMES.get(bank, bank),
                   '--candidate', args.candidate_version, args.candidate_commit, args.candidate_jar_sha256, *inputs]
        try:
            run = subprocess.run(command, env=env, check=True, capture_output=True, text=True, timeout=180)
            cases = json.loads(run.stdout)['cases']
            candidate = {case['file']: case for case in cases}
            if len(cases) != len(previous) or candidate.keys() != previous.keys():
                raise ValueError('Candidate returned a different set of input files.')
        except (subprocess.SubprocessError, ValueError, KeyError) as error:
            output['bankFailures'][bank] = (getattr(error, 'stderr', None) or str(error))[-4000:]
            continue
        output['comparedCases'] += len(previous)
        output['changedCases'].extend({'bank': bank, 'file': file, 'before': previous[file], 'after': candidate[file]}
                                      for file in sorted(previous) if previous[file] != candidate[file])

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(output, indent=2, ensure_ascii=False) + '\n')
    print(f"Compared {output['comparedCases']} cases; {len(output['changedCases'])} changed, "
          f"{len(output['bankFailures'])} bank runs failed. Report: {args.output}")
    return 1 if output['bankFailures'] else 0


if __name__ == '__main__':
    sys.exit(main())
