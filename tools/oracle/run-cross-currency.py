#!/usr/bin/env python3
"""Execute synthetic cross-currency cases with the pinned pinned PP core."""
import upstream
from datetime import datetime, timezone
import hashlib, json, os, subprocess
from pathlib import Path
from tempfile import TemporaryDirectory

root = Path(__file__).resolve().parents[2]
plugins = upstream.PLUGINS
java = str(upstream.JAVA)
core = plugins / upstream.PIN["jars"]['name.abuchen.portfolio']["file"]
ecj = upstream.COMPILER
harness = root / 'tools/oracle/CrossCurrencyOracle.java'
def sha(path): return hashlib.sha256(path.read_bytes()).hexdigest()
for path, expected in [(core, upstream.PIN["jars"]['name.abuchen.portfolio']["sha256"]), (ecj, upstream.COMPILER_SHA)]:
    if sha(path) != expected: raise SystemExit('Incorrect SHA-256: ' + str(path))
classpath = os.pathsep.join(map(str, [core] + sorted(p for p in plugins.glob('*.jar') if not p.name.startswith('name.abuchen.portfolio_'))))
with TemporaryDirectory(prefix='pp-cross-currency-') as classes:
    subprocess.run([str(java), '-jar', str(ecj), '-21', '-cp', classpath, '-d', classes, str(harness)], check=True)
    output = json.loads(subprocess.check_output([str(java), '-cp', classes + os.pathsep + classpath, 'CrossCurrencyOracle'], text=True))
output['provenance'] = {'coreSha256':sha(core),'compilerSha256':sha(ecj),'harnessSha256':sha(harness),'runnerSha256':sha(Path(__file__)),'executedAtUTC':datetime.now(timezone.utc).isoformat()}
print(json.dumps(output, indent=2, ensure_ascii=False))
