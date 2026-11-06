#!/usr/bin/env python3
"""Run only the installed, hash-verified PP 0.90.0 classes; write scratch JSON to stdout."""
import datetime, hashlib, json, os, pathlib, subprocess
root=pathlib.Path(__file__).resolve().parents[2]
plugins=pathlib.Path('/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins')
core=plugins/'name.abuchen.portfolio_0.90.0.jar'
compiler=root/'.local/oracle/ecj-3.39.0.jar'
source=pathlib.Path(__file__).with_name('JsonFilterProviderOracle.java')
java=plugins/'name.abuchen.zulu.jre.macosx.aarch64_21.0.5/jre/Contents/Home/bin/java'
hashfile=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
expected_core='0b261b31c829ff4fff9c6fcbfe8bdf0cb93d517e9396684ad891589238c7cec8'
expected_compiler='01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948'
if hashfile(core)!=expected_core or hashfile(compiler)!=expected_compiler: raise SystemExit('Core JAR or compiler hash mismatch')
classes=pathlib.Path('/private/tmp/portfolio-json-filter-provider-oracle-classes');classes.mkdir(exist_ok=True)
cp=os.pathsep.join(map(str,[core]+sorted(x for x in plugins.glob('*.jar') if not x.name.startswith('name.abuchen.portfolio_'))))
subprocess.run([str(java),'-jar',str(compiler),'-21','-cp',cp,'-d',str(classes),str(source)],check=True,capture_output=True,text=True)
output=json.loads(subprocess.check_output([str(java),'-cp',str(classes)+os.pathsep+cp,'JsonFilterProviderOracle'],text=True))
output['provenance']={'engine':'Portfolio Performance 0.90.0','commit':'789cbb149c2d891d9c353dbac467a15f91e5890b','coreSha256':expected_core,'compilerSha256':expected_compiler,'sourceSha256':hashfile(source),'runnerSha256':hashfile(pathlib.Path(__file__)),'executedAtUTC':datetime.datetime.now(datetime.timezone.utc).isoformat()}
print(json.dumps(output,indent=2,ensure_ascii=False))
