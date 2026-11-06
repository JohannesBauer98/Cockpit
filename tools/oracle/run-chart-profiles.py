#!/usr/bin/env python3
"""Load PP XML and invoke the original DataSeriesSerializer without a GUI."""
import datetime,hashlib,json,os,pathlib,subprocess,sys,tempfile
root=pathlib.Path(__file__).resolve().parents[2]
plugins=pathlib.Path(os.environ.get('PP_PLUGINS','/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins'))
core=plugins/'name.abuchen.portfolio_0.90.0.jar';ui=plugins/'name.abuchen.portfolio.ui_0.90.0.jar';ecj=root/'.local/oracle/ecj-3.39.0.jar';harness=pathlib.Path(__file__).with_name('ChartProfileOracle.java');source=pathlib.Path(sys.argv[1]).resolve();java=plugins/'name.abuchen.zulu.jre.macosx.aarch64_21.0.5/jre/Contents/Home/bin/java'
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
for p,expected in [(core,'0b261b31c829ff4fff9c6fcbfe8bdf0cb93d517e9396684ad891589238c7cec8'),(ui,'8678e8a1fc738a426ca0d5bdb7db59017df3184621184c9ad81e843c8c886587'),(ecj,'01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948')]:
 if sha(p)!=expected:raise SystemExit('Original-JAR-/Compiler-Prüfsumme stimmt nicht')
cp=os.pathsep.join(map(str,[core,ui]+sorted(p for p in plugins.glob('*.jar') if not p.name.startswith('name.abuchen.portfolio_') and not p.name.startswith('name.abuchen.portfolio.ui_'))))
with tempfile.TemporaryDirectory(prefix='chart-profiles-oracle-') as classes:
 subprocess.run([str(java),'-jar',str(ecj),'-21','-cp',cp,'-d',classes,str(harness)],check=True,capture_output=True,text=True)
 value=json.loads(subprocess.check_output([str(java),'-cp',classes+os.pathsep+cp,'ChartProfileOracle',str(source)],text=True))
value['provenance']={'coreSha256':sha(core),'uiSha256':sha(ui),'compilerSha256':sha(ecj),'harnessSha256':sha(harness),'runnerSha256':sha(pathlib.Path(__file__)),'inputSha256':sha(source),'executedAtUTC':datetime.datetime.now(datetime.timezone.utc).isoformat()}
print(json.dumps(value,ensure_ascii=False,indent=2))
