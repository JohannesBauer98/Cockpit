#!/usr/bin/env python3
"""Run the installed PP 0.90.0 dividend provider offline."""
from pathlib import Path
import datetime, hashlib, json, os, subprocess, sys

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from reference_cases import ReferenceCase, reference_url, reference_glob
root = Path(__file__).resolve().parents[2]
plugins = Path(os.environ.get('PP_PLUGINS', '/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins'))
java_home = Path(os.environ.get('JAVA_HOME', str(plugins / 'name.abuchen.zulu.jre.macosx.aarch64_21.0.5/jre/Contents/Home')))
compiler = Path(os.environ.get('PP_ECJ', str(root / '.local/oracle/ecj-3.39.0.jar')))
core = plugins / 'name.abuchen.portfolio_0.90.0.jar'
fixture = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else reference_url(('dividend-provider-fixtures.json'))
sha = lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
if not compiler.exists() or sha(compiler) != '01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948':
    sys.exit('The pinned Eclipse compiler is missing or has a different checksum.')
if not core.exists() or sha(core) != '0b261b31c829ff4fff9c6fcbfe8bdf0cb93d517e9396684ad891589238c7cec8':
    sys.exit('The pinned Portfolio Performance 0.90.0 JAR is missing or has a different checksum.')
classpath = os.pathsep.join(map(str, [core] + sorted(path for path in plugins.glob('*.jar') if not path.name.startswith('name.abuchen.portfolio_'))))
classes = root / '.local/oracle/dividend-classes'
classes.mkdir(parents=True, exist_ok=True)
java = str(java_home / 'bin/java')
harness = root / 'tools/oracle/DividendOracle.java'
subprocess.run([java, '-jar', str(compiler), '-21', '-cp', classpath, '-d', str(classes), str(harness)], check=True, capture_output=True, text=True)
parameters = [str(fixture)] + ([str(Path(sys.argv[2]).resolve()), str(Path(sys.argv[3]).resolve())] if len(sys.argv) > 3 else [])
result = json.loads(subprocess.check_output([java, '-cp', os.pathsep.join([str(classes), classpath]), 'DividendOracle'] + parameters, text=True))
result['provenance'] = {'engine':'Portfolio Performance','version':'0.90.0','sourceCommit':'789cbb149c2d891d9c353dbac467a15f91e5890b','coreJarSha256':sha(core),'fixtureSha256':sha(fixture),'harnessSha256':sha(harness),'compilerSha256':sha(compiler),'executedAt':datetime.datetime.now(datetime.timezone.utc).isoformat(),'network':'none; preloaded PageCache'}
if len(sys.argv) > 3:
    result['provenance']['xmlInputSha256'] = sha(Path(sys.argv[2]))
    result['provenance']['xmlOutputSha256'] = sha(Path(sys.argv[3]))
result['provenance']['mergeModel'] = 'UpdateDividendsJob algorithm using original Security and DividendEvent equality'
print(json.dumps(result, ensure_ascii=False, indent=2))
