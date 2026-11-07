#!/usr/bin/env python3
"""Run original PP InvestmentPlan scheduling with synthetic inputs."""
import upstream
from pathlib import Path
from tempfile import TemporaryDirectory
import datetime, hashlib, json, os, subprocess, sys
root=Path(__file__).resolve().parents[2]
fixture=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else root/'tools/oracle/PlanCalendarOracle.java'
plugins=upstream.PLUGINS
jar=plugins/upstream.PIN["jars"]['name.abuchen.portfolio']["file"]
java=str(upstream.JAVA)
compiler=upstream.COMPILER
harness=root/'tools/oracle/PlanCalendarOracle.java'
sha=lambda p:hashlib.sha256(Path(p).read_bytes()).hexdigest()
for path,expected in [(jar,upstream.PIN["jars"]['name.abuchen.portfolio']["sha256"]),(compiler,upstream.COMPILER_SHA)]:
 if sha(path)!=expected: raise SystemExit('Hash mismatch: '+str(path))
cp=os.pathsep.join(map(str,[jar]+sorted(p for p in plugins.glob('*.jar') if not p.name.startswith('name.abuchen.portfolio_'))))
with TemporaryDirectory(prefix='pp-plan-next-') as classes:
 subprocess.run([str(java),'-jar',str(compiler),'-21','-cp',cp,'-d',classes,str(harness)],check=True)
 cases=json.loads(subprocess.check_output([str(java),'-cp',classes+os.pathsep+cp,'PlanCalendarOracle'],text=True))
print(json.dumps({'cases':cases,'provenance':{'sourceCommit':upstream.COMMIT,'engine':f'PP {upstream.VERSION} InvestmentPlan.getDateOfNextTransactionToBeGenerated','coreJarSha256':sha(jar),'compilerSha256':sha(compiler),'harnessSha256':sha(harness),'runnerSha256':sha(__file__),'fixtureSha256':sha(fixture),'executedAt':datetime.datetime.now(datetime.timezone.utc).isoformat(),'locale':'de-DE','limits':'Synthetic plans and preexisting transaction dates; no generation or persistence performed.'}},ensure_ascii=False,indent=2))
