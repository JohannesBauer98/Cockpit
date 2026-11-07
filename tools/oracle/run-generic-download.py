#!/usr/bin/env python3
"""Execute unchanged original generic-provider iteration with synthetic transport only."""
import upstream
from pathlib import Path
import datetime, hashlib, json, os, subprocess, sys, tempfile

root = Path(__file__).resolve().parents[2]
plugins = upstream.PLUGINS
core = plugins / upstream.PIN["jars"]['name.abuchen.portfolio']["file"]
compiler = upstream.COMPILER
java = str(upstream.JAVA)
harness = Path(__file__).with_name('GenericQuoteDownloadOracle.java')
source = Path(sys.argv[1]).resolve()
digest = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
assert digest(core) == upstream.PIN["jars"]['name.abuchen.portfolio']["sha256"]
assert digest(compiler) == upstream.COMPILER_SHA
classpath = os.pathsep.join(map(str, [core] + sorted(p for p in plugins.glob('*.jar') if not p.name.startswith('name.abuchen.portfolio_'))))
with tempfile.TemporaryDirectory(prefix='pp-generic-download-') as classes:
    result = subprocess.run([str(java), '-jar', str(compiler), '-21', '-cp', classpath, '-d', classes, str(harness)], capture_output=True, text=True)
    if result.returncode: raise SystemExit(result.stderr)
    output = json.loads(subprocess.check_output([str(java), '-cp', classes + os.pathsep + classpath, 'GenericQuoteDownloadOracle', str(source)], text=True))
output['provenance'] = {'engine':'Portfolio Performance','version':upstream.VERSION,'sourceCommit':upstream.COMMIT,'coreJarSha256':digest(core),'compilerSha256':digest(compiler),'inputSha256':digest(source),'harnessSha256':digest(harness),'runnerSha256':digest(Path(__file__)),'executedAt':datetime.datetime.now(datetime.timezone.utc).isoformat()}
print(json.dumps(output,ensure_ascii=False,indent=2))
