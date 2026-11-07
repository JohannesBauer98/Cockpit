#!/usr/bin/env python3
"""Load PP XML and invoke the original DataSeriesSerializer without a GUI."""
import upstream
import datetime,hashlib,json,os,pathlib,subprocess,sys,tempfile
root=pathlib.Path(__file__).resolve().parents[2]
plugins=upstream.PLUGINS
core=plugins/upstream.PIN["jars"]['name.abuchen.portfolio']["file"];ui=plugins/upstream.PIN["jars"]['name.abuchen.portfolio.ui']["file"];ecj=upstream.COMPILER;harness=pathlib.Path(__file__).with_name('ChartProfileOracle.java');source=pathlib.Path(sys.argv[1]).resolve();java=str(upstream.JAVA)
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
for p,expected in [(core,upstream.PIN["jars"]['name.abuchen.portfolio']["sha256"]),(ui,upstream.PIN["jars"]['name.abuchen.portfolio.ui']["sha256"]),(ecj,upstream.COMPILER_SHA)]:
 if sha(p)!=expected:raise SystemExit('Unexpected original JAR or compiler checksum')
cp=os.pathsep.join(map(str,[core,ui]+sorted(p for p in plugins.glob('*.jar') if not p.name.startswith('name.abuchen.portfolio_') and not p.name.startswith('name.abuchen.portfolio.ui_'))))
with tempfile.TemporaryDirectory(prefix='chart-profiles-oracle-') as classes:
 subprocess.run([str(java),'-jar',str(ecj),'-21','-cp',cp,'-d',classes,str(harness)],check=True,capture_output=True,text=True)
 value=json.loads(subprocess.check_output([str(java),'-cp',classes+os.pathsep+cp,'ChartProfileOracle',str(source)],text=True))
value['provenance']={'coreSha256':sha(core),'uiSha256':sha(ui),'compilerSha256':sha(ecj),'harnessSha256':sha(harness),'runnerSha256':sha(pathlib.Path(__file__)),'inputSha256':sha(source),'executedAtUTC':datetime.datetime.now(datetime.timezone.utc).isoformat()}
print(json.dumps(value,ensure_ascii=False,indent=2))
