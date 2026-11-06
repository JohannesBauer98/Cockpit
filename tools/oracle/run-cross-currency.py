#!/usr/bin/env python3
"""Execute synthetic cross-currency cases with the pinned PP 0.90.0 core."""
from datetime import datetime, timezone
import hashlib, json, os, subprocess
from pathlib import Path
from tempfile import TemporaryDirectory

root = Path(__file__).resolve().parents[2]
plugins = Path(os.environ.get('PP_PLUGINS', '/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins'))
java = Path(os.environ.get('JAVA_HOME', str(plugins / 'name.abuchen.zulu.jre.macosx.aarch64_21.0.5/jre/Contents/Home'))) / 'bin/java'
core = plugins / 'name.abuchen.portfolio_0.90.0.jar'
ecj = Path(os.environ.get('PP_ECJ', str(root / '.local/oracle/ecj-3.39.0.jar')))
harness = root / 'tools/oracle/CrossCurrencyOracle.java'
def sha(path): return hashlib.sha256(path.read_bytes()).hexdigest()
for path, expected in [(core, '0b261b31c829ff4fff9c6fcbfe8bdf0cb93d517e9396684ad891589238c7cec8'), (ecj, '01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948')]:
    if sha(path) != expected: raise SystemExit('Incorrect SHA-256: ' + str(path))
classpath = os.pathsep.join(map(str, [core] + sorted(p for p in plugins.glob('*.jar') if not p.name.startswith('name.abuchen.portfolio_'))))
with TemporaryDirectory(prefix='pp-cross-currency-') as classes:
    subprocess.run([str(java), '-jar', str(ecj), '-21', '-cp', classpath, '-d', classes, str(harness)], check=True)
    output = json.loads(subprocess.check_output([str(java), '-cp', classes + os.pathsep + classpath, 'CrossCurrencyOracle'], text=True))
output['provenance'] = {'coreSha256':sha(core),'compilerSha256':sha(ecj),'harnessSha256':sha(harness),'runnerSha256':sha(Path(__file__)),'executedAtUTC':datetime.now(timezone.utc).isoformat()}
print(json.dumps(output, indent=2, ensure_ascii=False))
