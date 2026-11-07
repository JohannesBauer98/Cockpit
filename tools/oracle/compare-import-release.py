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
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from reference_cases import ReferenceCase, reference_url, reference_glob


ROOT = Path(__file__).resolve().parents[2]
FIXTURES = Path('name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf')
FLEX_FIXTURES = FIXTURES.with_name('ibflex')
JAVA = Path('name.abuchen.portfolio/src/name/abuchen/portfolio')
REGISTRY = JAVA / 'datatransfer/pdf/PDFImportAssistant.java'
EXTRACTOR_NAMES = {'n26bankag': 'n26', 'c24bankgmbh': 'c24'}
DEFAULT_PLUGINS = '/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins'
CSV_MATRICES = ('csv-explicit-matrix', 'csv-rate-only', 'csv-additional-fx', 'csv-holdings-fx')
FLEX_REPORTS = ('ibflex', 'ibflex-position-transfer', 'ibflex-trade-categories',
                'ibflex-multiple-accounts', 'ibflex-protected/original')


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


def run_oracle(runner, args, env):
    command = [sys.executable, str(ROOT / 'tools/oracle' / runner), *map(str, args)]
    result = subprocess.run(command, env=env, check=True, capture_output=True, text=True, timeout=180)
    return json.loads(result.stdout)


def compare_cases(before, after, identifier):
    old = {case[identifier]: case for case in before}
    new = {case[identifier]: case for case in after}
    if len(old) != len(before) or len(new) != len(after) or old.keys() != new.keys():
        raise ValueError('Candidate returned a different set of input cases.')
    return [{'case': key, 'before': old[key], 'after': new[key]}
            for key in sorted(old) if old[key] != new[key]]


def auxiliary_comparisons(baseline_source, baseline_env, candidate_source, candidate_env, candidate, pinned):
    reference = ROOT / 'reference'
    comparisons = {}

    def provenance(report):
        data = json.loads((reference / f'{report}.pp-0.90.0.json').read_text())['provenance']
        if data['sourceCommit'] != pinned['sourceCommit'] or data['coreJarSha256'] != pinned['coreJarSha256']:
            raise ValueError(f'Baseline provenance differs for {report}.')
        return data

    for name in CSV_MATRICES:
        try:
            origin = provenance(name)
            path = reference / 'importers' / origin['fixture']
            if sha256(path) != origin['fixtureSha256']:
                raise ValueError(f'Baseline CSV fixture bytes differ for {name}.')
            before = run_oracle('run-csv.py', [path, '--source', baseline_source], baseline_env)
            after = run_oracle('run-csv.py', [path, '--source', candidate_source, *candidate], candidate_env)
            comparisons[name] = {
                'comparedCases': len(before['cases']),
                'changedCases': compare_cases(before['cases'], after['cases'], 'id'),
                'currencyCodes': changes(dict.fromkeys(before['currencyCodes']), dict.fromkeys(after['currencyCodes'])),
                'baselineProvenance': before['provenance'], 'candidateProvenance': after['provenance'],
            }
        except (OSError, subprocess.SubprocessError, ValueError, KeyError) as error:
            comparisons[name] = {'failure': (getattr(error, 'stderr', None) or str(error))[-4000:]}

    try:
        folders = (reference, reference / 'importers', reference / 'ibflex-trade-categories',
                   reference / 'ibflex-protected')
        paths = []
        for report in FLEX_REPORTS:
            for fixture in provenance(report)['fixtures']:
                matches = [folder / fixture['file'] for folder in folders if (folder / fixture['file']).is_file()]
                if len(matches) != 1 or sha256(matches[0]) != fixture['sha256']:
                    raise ValueError(f"Missing or changed Flex fixture {fixture['file']}.")
                paths.append(matches[0])
        before = run_oracle('run-pdf.py', ['ibflex', *paths], baseline_env)
        after = run_oracle('run-pdf.py', ['ibflex', *candidate, *paths], candidate_env)
        comparisons['ibflex'] = {
            'comparedCases': len(before['cases']),
            'changedCases': compare_cases(before['cases'], after['cases'], 'file'),
            'baselineProvenance': before['provenance'], 'candidateProvenance': after['provenance'],
        }
    except (OSError, subprocess.SubprocessError, ValueError, KeyError) as error:
        comparisons['ibflex'] = {'failure': (getattr(error, 'stderr', None) or str(error))[-4000:]}
    return comparisons


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--baseline-source', type=Path, default=ROOT / 'work/pp-0.90.0')
    parser.add_argument('--baseline-values', type=Path, default=ROOT / '.local/oracle/native-pdf-corpus-values.json')
    parser.add_argument('--baseline-plugins', type=Path, default=Path(DEFAULT_PLUGINS))
    parser.add_argument('--candidate-source', type=Path, required=True)
    parser.add_argument('--candidate-version', required=True)
    parser.add_argument('--candidate-commit', required=True)
    parser.add_argument('--candidate-plugins', type=Path, required=True)
    parser.add_argument('--candidate-jar-sha256', required=True)
    parser.add_argument('--bank', action='append', help='Run only the selected PDF banks. Repeat for multiple banks.')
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
    def flex_fixtures(source):
        return {path.name: sha256(path) for path in (source / FLEX_FIXTURES).glob('*.xml')}

    tracked = json.loads((reference_url(('native-pdf-corpus.comparison.json'))).read_text())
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
        'upstreamFlexFixtures': changes(flex_fixtures(args.baseline_source), flex_fixtures(args.candidate_source)),
        'comparedCases': 0, 'changedCases': [], 'bankFailures': {}, 'additionalComparisons': {},
    }
    candidate_args = ['--candidate', args.candidate_version, args.candidate_commit, args.candidate_jar_sha256]
    env = dict(os.environ, PP_PLUGINS=str(args.candidate_plugins.resolve()))
    for key in ('PP_PDF_SECURITY_ISIN', 'PP_PDF_SECURITY_CURRENCY'):
        env.pop(key, None)
    if not args.bank:
        baseline_env = dict(env, PP_PLUGINS=str(args.baseline_plugins.resolve()))
        baseline_env.pop('JAVA_HOME', None)
        output['additionalComparisons'] = auxiliary_comparisons(
            args.baseline_source, baseline_env, args.candidate_source, env, candidate_args, output['baseline'])
    for bank in sorted(selected):
        previous = {case['file']: case for case in banks[bank]['cases']}
        inputs = [str((args.baseline_source / FIXTURES / bank / file).resolve()) for file in sorted(previous)]
        try:
            cases = run_oracle('run-pdf.py', [EXTRACTOR_NAMES.get(bank, bank), *candidate_args, *inputs], env)['cases']
            candidate = {case['file']: case for case in cases}
            if len(cases) != len(previous) or candidate.keys() != previous.keys():
                raise ValueError('Candidate returned a different set of input files.')
        except (OSError, subprocess.SubprocessError, ValueError, KeyError) as error:
            output['bankFailures'][bank] = (getattr(error, 'stderr', None) or str(error))[-4000:]
            continue
        output['comparedCases'] += len(previous)
        output['changedCases'].extend({'bank': bank, 'file': file, 'before': previous[file], 'after': candidate[file]}
                                      for file in sorted(previous) if previous[file] != candidate[file])

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(output, indent=2, ensure_ascii=False) + '\n')
    print(f"Compared {output['comparedCases']} cases; {len(output['changedCases'])} changed, "
          f"{len(output['bankFailures'])} bank runs failed. Report: {args.output}")
    additional = output['additionalComparisons'].values()
    failures = sum('failure' in report for report in additional)
    if additional:
        print(f"Compared {sum(report.get('comparedCases', 0) for report in additional)} CSV and Flex cases; "
              f"{sum(len(report.get('changedCases', [])) for report in additional)} changed, {failures} runs failed.")
    return 1 if output['bankFailures'] or failures else 0


if __name__ == '__main__':
    sys.exit(main())
