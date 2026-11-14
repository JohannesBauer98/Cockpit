#!/usr/bin/env python3
"""Run original PP portfolio/account CSV extractors with explicit column formats."""
import upstream
import runtime
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from reference_cases import ReferenceCase, reference_url, reference_glob

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_PLUGINS = str(upstream.PLUGINS)
EXPECTED_COMPILER = upstream.COMPILER_SHA
CSV_SOURCE = 'name.abuchen.portfolio/src/name/abuchen/portfolio/datatransfer/csv'


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('fixture', type=Path)
    parser.add_argument('--source', type=Path, default=ROOT / f'work/pp-{upstream.VERSION}')
    parser.add_argument('--candidate', nargs=3, metavar=('VERSION', 'SOURCE_COMMIT', 'JAR_SHA256'))
    args = parser.parse_args()
    baseline = upstream.provenance()
    version, commit, expected_jar = args.candidate or (
        baseline['version'], baseline['sourceCommit'], baseline['coreJarSha256'])
    if not (re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', version)
            and re.fullmatch(r'[a-f0-9]{40}', commit) and re.fullmatch(r'[a-f0-9]{64}', expected_jar)):
        parser.error('Provide the release version, full Git commit, and core JAR SHA-256.')
    plugins = upstream.PLUGINS
    jar = plugins / f'name.abuchen.portfolio_{version}.jar'
    compiler = upstream.COMPILER
    harness = ROOT / 'tools/oracle/CSVOracle.java'
    for path, expected in ((jar, expected_jar), (compiler, EXPECTED_COMPILER)):
        if not path.is_file() or sha256(path) != expected:
            parser.error(f'Missing JAR or unexpected hash for {path}.')
    java_home = upstream.JAVA_HOME
    java = str(upstream.JAVA)
    classpath = os.pathsep.join(map(str, [jar, *sorted(
        p for p in plugins.glob('*.jar') if not p.name.startswith('name.abuchen.portfolio_'))]))
    with TemporaryDirectory(prefix='pp-csv-') as classes:
        runtime.compile_harness([str(harness)], classes, classpath=classpath,
                                core_override=(jar, expected_jar), check=True)
        command = [java, '-cp', classes + os.pathsep + classpath, 'CSVOracle']
        cases = json.loads(subprocess.check_output([*command, str(args.fixture.resolve())], text=True))
        currencies = json.loads(subprocess.check_output([*command, '--currencies'], text=True))
    source = args.source / CSV_SOURCE
    source_files = ['CSVPortfolioTransactionExtractor.java', 'CSVAccountTransactionExtractor.java',
                    'BaseCSVExtractor.java', 'CSVExtractor.java', 'CSVImporter.java']
    print(runtime.dumps({'currencyCodes': currencies, 'cases': cases, 'provenance': {
        'engine': 'CSVPortfolioTransactionExtractor.extract / CSVAccountTransactionExtractor.extract',
        'version': version, 'sourceCommit': commit, 'coreJarSha256': expected_jar,
        'executedAt': datetime.datetime.now(datetime.timezone.utc).isoformat(),
        'compilerSha256': EXPECTED_COMPILER, 'harnessSha256': sha256(harness),
        'runnerSha256': sha256(Path(__file__)), 'fixture': args.fixture.name, 'fixtureSha256': sha256(args.fixture),
        'sourceHashes': {name: sha256(source / name) for name in source_files if (source / name).is_file()},
        'limits': 'Explicit row arrays and original extractor only. Excludes CSV text tokenization, GUI mapping and import commit.',
    }}, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
