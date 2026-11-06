#!/usr/bin/env python3
"""Execute unchanged PP provider parsers with a fixture-only HTTP class on an isolated classpath."""
from pathlib import Path
import argparse
import datetime
import hashlib
import json
import os
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('source', type=Path)
args = parser.parse_args()
source = args.source.resolve()
plugins = Path(os.environ.get('PP_PLUGINS', '/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins'))
java_home = Path(os.environ.get('JAVA_HOME', str(plugins / 'name.abuchen.zulu.jre.macosx.aarch64_21.0.5/jre/Contents/Home')))
compiler = Path(os.environ.get('PP_ECJ', str(root / '.local/oracle/ecj-3.39.0.jar')))
core = plugins / 'name.abuchen.portfolio_0.90.0.jar'
harness = root / 'tools/oracle/ProviderResponseOracle.java'
transport = root / 'tools/oracle/http-fixture/WebAccess.java'
sha256 = lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
compiler_hash = '01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948'
core_hash = '0b261b31c829ff4fff9c6fcbfe8bdf0cb93d517e9396684ad891589238c7cec8'
if not compiler.exists() or sha256(compiler) != compiler_hash or not core.exists() or sha256(core) != core_hash:
    sys.exit('The pinned Portfolio Performance JAR or ECJ compiler is missing or has a different checksum.')
classpath = os.pathsep.join(map(str, [core] + sorted(p for p in plugins.glob('*.jar') if not p.name.startswith('name.abuchen.portfolio_'))))
java = str(java_home / 'bin/java')
with tempfile.TemporaryDirectory(prefix='pp-provider-fixture-') as classes:
    subprocess.run([java, '-jar', str(compiler), '-21', '-cp', classpath, '-d', classes, str(harness), str(transport)], check=True, capture_output=True, text=True)
    output = json.loads(subprocess.check_output([java, '-cp', os.pathsep.join([classes, classpath]), 'ProviderResponseOracle', str(source)], text=True))
output['provenance'] = {
    'engine': 'Portfolio Performance', 'version': '0.90.0',
    'sourceCommit': '789cbb149c2d891d9c353dbac467a15f91e5890b',
    'coreJarSha256': core_hash, 'inputSha256': sha256(source),
    'harnessSha256': sha256(harness), 'transportFixtureSha256': sha256(transport),
    'compilerSha256': compiler_hash, 'executedAt': datetime.datetime.now(datetime.timezone.utc).isoformat(),
}
print(json.dumps(output, ensure_ascii=False, indent=2))
if output['errors'] or any(case['errors'] for case in output['cases']):
    sys.exit(1)
