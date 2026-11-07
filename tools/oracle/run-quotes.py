#!/usr/bin/env python3
"""Run original PP quote parsers/merge; ECB_COMBINED_LIVE explicitly fetches public ECB data."""
import upstream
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
plugins = upstream.PLUGINS
java_home = upstream.JAVA_HOME
compiler = upstream.COMPILER
core = plugins / upstream.PIN["jars"]['name.abuchen.portfolio']["file"]
harness = root / 'tools/oracle/QuoteOracle.java'
sha256 = lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
compiler_hash = upstream.COMPILER_SHA
if not compiler.exists() or sha256(compiler) != compiler_hash:
    sys.exit('The pinned ECJ 3.39.0 compiler is missing or has a different SHA-256 checksum.')
classpath = os.pathsep.join(map(str, [core] + sorted(p for p in plugins.glob('*.jar') if not p.name.startswith('name.abuchen.portfolio_'))))
classes = root / '.local/oracle/quote-classes'
classes.mkdir(parents=True, exist_ok=True)
java = str(upstream.JAVA)
subprocess.run([java, '-jar', str(compiler), '-21', '-cp', classpath, '-d', str(classes), str(harness)], check=True, capture_output=True, text=True)
output = json.loads(subprocess.check_output([java, '-cp', os.pathsep.join([str(classes), classpath]), 'QuoteOracle', str(source), arguments.provider], text=True))
output['provenance'] = {'engine': 'Portfolio Performance', 'version': upstream.VERSION, 'sourceCommit': upstream.COMMIT, 'coreJarSha256': sha256(core), 'inputSha256': sha256(source), 'harnessSha256': sha256(harness), 'compilerSha256': compiler_hash, 'executedAt': datetime.datetime.now(datetime.timezone.utc).isoformat()}
print(json.dumps(output, ensure_ascii=False, indent=2))
if output['errors']:
    sys.exit(1)
