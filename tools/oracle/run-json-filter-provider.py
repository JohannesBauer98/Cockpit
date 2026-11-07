#!/usr/bin/env python3
"""Run only the installed, hash-verified pinned PP classes; write scratch JSON to stdout."""
import upstream
import datetime, hashlib, json, os, pathlib, subprocess
root=pathlib.Path(__file__).resolve().parents[2]
plugins=upstream.PLUGINS
core=plugins/upstream.PIN["jars"]['name.abuchen.portfolio']["file"]
compiler=upstream.COMPILER
source=pathlib.Path(__file__).with_name('JsonFilterProviderOracle.java')
java=str(upstream.JAVA)
hashfile=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
expected_core=upstream.PIN["jars"]['name.abuchen.portfolio']["sha256"]
expected_compiler=upstream.COMPILER_SHA
if hashfile(core)!=expected_core or hashfile(compiler)!=expected_compiler: raise SystemExit('Core JAR or compiler hash mismatch')
classes=root / '.local/oracle/portfolio-json-filter-provider-oracle-classes';classes.mkdir(parents=True,exist_ok=True)
cp=os.pathsep.join(map(str,[core]+sorted(x for x in plugins.glob('*.jar') if not x.name.startswith('name.abuchen.portfolio_'))))
subprocess.run([str(java),'-jar',str(compiler),'-21','-cp',cp,'-d',str(classes),str(source)],check=True,capture_output=True,text=True)
output=json.loads(subprocess.check_output([str(java),'-cp',str(classes)+os.pathsep+cp,'JsonFilterProviderOracle'],text=True))
output['provenance']={'engine':f'Portfolio Performance {upstream.VERSION}','commit':upstream.COMMIT,'coreSha256':expected_core,'compilerSha256':expected_compiler,'sourceSha256':hashfile(source),'runnerSha256':hashfile(pathlib.Path(__file__)),'executedAtUTC':datetime.datetime.now(datetime.timezone.utc).isoformat()}
print(json.dumps(output,indent=2,ensure_ascii=False))
