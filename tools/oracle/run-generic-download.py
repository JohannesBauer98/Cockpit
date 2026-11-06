#!/usr/bin/env python3
"""Execute unchanged original generic-provider iteration with synthetic transport only."""
from pathlib import Path
import datetime, hashlib, json, os, subprocess, sys, tempfile

root = Path(__file__).resolve().parents[2]
plugins = Path('/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins')
core = plugins / 'name.abuchen.portfolio_0.90.0.jar'
compiler = root / '.local/oracle/ecj-3.39.0.jar'
java = plugins / 'name.abuchen.zulu.jre.macosx.aarch64_21.0.5/jre/Contents/Home/bin/java'
harness = Path(__file__).with_name('GenericQuoteDownloadOracle.java')
source = Path(sys.argv[1]).resolve()
digest = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
assert digest(core) == '0b261b31c829ff4fff9c6fcbfe8bdf0cb93d517e9396684ad891589238c7cec8'
assert digest(compiler) == '01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948'
classpath = os.pathsep.join(map(str, [core] + sorted(p for p in plugins.glob('*.jar') if not p.name.startswith('name.abuchen.portfolio_'))))
with tempfile.TemporaryDirectory(prefix='pp-generic-download-') as classes:
    result = subprocess.run([str(java), '-jar', str(compiler), '-21', '-cp', classpath, '-d', classes, str(harness)], capture_output=True, text=True)
    if result.returncode: raise SystemExit(result.stderr)
    output = json.loads(subprocess.check_output([str(java), '-cp', classes + os.pathsep + classpath, 'GenericQuoteDownloadOracle', str(source)], text=True))
output['provenance'] = {'engine':'Portfolio Performance','version':'0.90.0','sourceCommit':'789cbb149c2d891d9c353dbac467a15f91e5890b','coreJarSha256':digest(core),'compilerSha256':digest(compiler),'inputSha256':digest(source),'harnessSha256':digest(harness),'runnerSha256':digest(Path(__file__)),'executedAt':datetime.datetime.now(datetime.timezone.utc).isoformat()}
print(json.dumps(output,ensure_ascii=False,indent=2))
