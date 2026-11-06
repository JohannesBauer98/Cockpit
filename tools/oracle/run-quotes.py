#!/usr/bin/env python3
"""Run original PP quote parsers/merge; ECB_COMBINED_LIVE explicitly fetches public ECB data."""
from pathlib import Path
import argparse
import datetime
import hashlib
import json
import os
import subprocess
import sys

root = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('source')
parser.add_argument('--provider', choices=['AMFI', 'ECB', 'EUROSTAT', 'SECURITY_MERGE', 'ECB_COMBINED_LIVE', 'COINGECKO', 'SECURITY_LATEST', 'LATEST_XML', 'PROVIDER_LATEST', 'SECURITY_SEARCH', 'RETIRED_PROVIDER'], default='ECB')
arguments = parser.parse_args()
source = Path(arguments.source).resolve()
plugins = Path(os.environ.get('PP_PLUGINS', '/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins'))
java_home = Path(os.environ.get('JAVA_HOME', str(plugins / 'name.abuchen.zulu.jre.macosx.aarch64_21.0.5/jre/Contents/Home')))
compiler = Path(os.environ.get('PP_ECJ', str(root / '.local/oracle/ecj-3.39.0.jar')))
core = plugins / 'name.abuchen.portfolio_0.90.0.jar'
harness = root / 'tools/oracle/QuoteOracle.java'
sha256 = lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
compiler_hash = '01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948'
if not compiler.exists() or sha256(compiler) != compiler_hash:
    sys.exit('Der geprüfte ECJ-Compiler 3.39.0 fehlt oder seine SHA256-Prüfsumme stimmt nicht.')
classpath = os.pathsep.join(map(str, [core] + sorted(p for p in plugins.glob('*.jar') if not p.name.startswith('name.abuchen.portfolio_'))))
classes = root / '.local/oracle/quote-classes'
classes.mkdir(parents=True, exist_ok=True)
java = str(java_home / 'bin/java')
subprocess.run([java, '-jar', str(compiler), '-21', '-cp', classpath, '-d', str(classes), str(harness)], check=True, capture_output=True, text=True)
output = json.loads(subprocess.check_output([java, '-cp', os.pathsep.join([str(classes), classpath]), 'QuoteOracle', str(source), arguments.provider], text=True))
output['provenance'] = {'engine': 'Portfolio Performance', 'version': '0.90.0', 'sourceCommit': '789cbb149c2d891d9c353dbac467a15f91e5890b', 'coreJarSha256': sha256(core), 'inputSha256': sha256(source), 'harnessSha256': sha256(harness), 'compilerSha256': compiler_hash, 'executedAt': datetime.datetime.now(datetime.timezone.utc).isoformat()}
print(json.dumps(output, ensure_ascii=False, indent=2))
if output['errors']:
    sys.exit(1)
