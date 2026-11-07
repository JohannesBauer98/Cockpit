#!/usr/bin/env python3
"""Original PP CSV portfolio extract and InsertAction, with explicit target context."""
from pathlib import Path
from tempfile import TemporaryDirectory
import datetime, hashlib, json, os, subprocess, sys

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from reference_cases import ReferenceCase, reference_url, reference_glob
root=Path(__file__).resolve().parents[2]
fixture=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else reference_url(('csv-position-fixtures.json'))
plugins=Path(os.environ.get('PP_PLUGINS','/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins'))
jar=plugins/'name.abuchen.portfolio_0.90.0.jar'
java=Path(os.environ.get('JAVA_HOME',str(plugins/'name.abuchen.zulu.jre.macosx.aarch64_21.0.5/jre/Contents/Home')))/'bin/java'
compiler=Path(os.environ.get('PP_ECJ',str(root/'.local/oracle/ecj-3.39.0.jar')))
harness=root/'tools/oracle/CSVPortfolioPositionOracle.java'
sha=lambda p:hashlib.sha256(Path(p).read_bytes()).hexdigest()
for path,expected in [(jar,'0b261b31c829ff4fff9c6fcbfe8bdf0cb93d517e9396684ad891589238c7cec8'),(compiler,'01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948')]:
 if sha(path)!=expected: raise SystemExit('Hash mismatch: '+str(path))
cp=os.pathsep.join(map(str,[jar]+sorted(p for p in plugins.glob('*.jar') if not p.name.startswith('name.abuchen.portfolio_'))))
with TemporaryDirectory(prefix='pp-csv-position-') as classes:
 subprocess.run([str(java),'-jar',str(compiler),'-21','-cp',cp,'-d',classes,str(harness)],check=True)
 cases=json.loads(subprocess.check_output([str(java),'-cp',classes+os.pathsep+cp,'CSVPortfolioPositionOracle',str(fixture)],text=True))
print(json.dumps({'cases':cases,'provenance':{'sourceCommit':'789cbb149c2d891d9c353dbac467a15f91e5890b','engine':'PP 0.90.0 CSV extractor and actual InsertAction.apply','coreJarSha256':sha(jar),'compilerSha256':sha(compiler),'harnessSha256':sha(harness),'runnerSha256':sha(__file__),'fixtureSha256':sha(fixture),'executedAt':datetime.datetime.now(datetime.timezone.utc).isoformat(),'locale':'de-DE','limits':'Synthetic row arrays with explicit column formats; CSV UI and text tokenizer not executed. Missing quote date uses original LocalDate.now and actual execution day.'}},ensure_ascii=False,indent=2))
