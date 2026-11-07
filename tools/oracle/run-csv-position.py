#!/usr/bin/env python3
"""Original PP CSV portfolio extract and InsertAction, with explicit target context."""
import upstream
from pathlib import Path
from tempfile import TemporaryDirectory
import datetime, hashlib, json, os, subprocess, sys

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from reference_cases import ReferenceCase, reference_url, reference_glob
root=Path(__file__).resolve().parents[2]
fixture=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else reference_url(('csv-position-fixtures.json'))
plugins=upstream.PLUGINS
jar=plugins/upstream.PIN["jars"]['name.abuchen.portfolio']["file"]
java=str(upstream.JAVA)
compiler=upstream.COMPILER
harness=root/'tools/oracle/CSVPortfolioPositionOracle.java'
sha=lambda p:hashlib.sha256(Path(p).read_bytes()).hexdigest()
for path,expected in [(jar,upstream.PIN["jars"]['name.abuchen.portfolio']["sha256"]),(compiler,upstream.COMPILER_SHA)]:
 if sha(path)!=expected: raise SystemExit('Hash mismatch: '+str(path))
cp=os.pathsep.join(map(str,[jar]+sorted(p for p in plugins.glob('*.jar') if not p.name.startswith('name.abuchen.portfolio_'))))
with TemporaryDirectory(prefix='pp-csv-position-') as classes:
 subprocess.run([str(java),'-jar',str(compiler),'-21','-cp',cp,'-d',classes,str(harness)],check=True)
 cases=json.loads(subprocess.check_output([str(java),'-cp',classes+os.pathsep+cp,'CSVPortfolioPositionOracle',str(fixture)],text=True))
print(json.dumps({'cases':cases,'provenance':{'sourceCommit':upstream.COMMIT,'engine':f'PP {upstream.VERSION} CSV extractor and actual InsertAction.apply','coreJarSha256':sha(jar),'compilerSha256':sha(compiler),'harnessSha256':sha(harness),'runnerSha256':sha(__file__),'fixtureSha256':sha(fixture),'executedAt':datetime.datetime.now(datetime.timezone.utc).isoformat(),'locale':'de-DE','limits':'Synthetic row arrays with explicit column formats; CSV UI and text tokenizer not executed. Missing quote date uses original LocalDate.now and actual execution day.'}},ensure_ascii=False,indent=2))
