#!/usr/bin/env python3
"""Run original PP portfolio/account CSV extractors with explicit column formats; not the UI/tokenizer."""
from pathlib import Path
import datetime,hashlib,json,os,subprocess,sys
root=Path(__file__).resolve().parents[2]
if len(sys.argv)!=2:raise SystemExit('Usage: run-csv.py <scenario-rows.json>')
fixture=Path(sys.argv[1]).resolve();plugins=Path('/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins');jar=plugins/'name.abuchen.portfolio_0.90.0.jar';java=plugins/'name.abuchen.zulu.jre.macosx.aarch64_21.0.5/jre/Contents/Home/bin/java';compiler=root/'.local/oracle/ecj-3.39.0.jar';harness=root/'tools/oracle/CSVOracle.java';sha=lambda p:hashlib.sha256(Path(p).read_bytes()).hexdigest()
expected='01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948'
if sha(compiler)!=expected:raise SystemExit('ECJ hash differs')
expectedJar=json.loads((root/'reference/fintechgroupbank.pp-0.90.0.json').read_text())['provenance']['coreJarSha256']
if sha(jar)!=expectedJar:raise SystemExit('Pinned PP0.90.0 JAR hash differs')
classes=root/'.local/oracle/csv-classes';classes.mkdir(parents=True,exist_ok=True)
cp=os.pathsep.join(map(str,[jar]+sorted(p for p in plugins.glob('*.jar') if not p.name.startswith('name.abuchen.portfolio_'))))
r=subprocess.run([str(java),'-jar',str(compiler),'-21','-cp',cp,'-d',str(classes),str(harness)],capture_output=True,text=True)
if r.returncode:raise SystemExit(r.stdout+r.stderr)
r=subprocess.run([str(java),'-cp',str(classes)+os.pathsep+cp,'CSVOracle',str(fixture)],capture_output=True,text=True)
if r.returncode:raise SystemExit(r.stderr)
source=root/'work/pp-0.90.0/name.abuchen.portfolio/src/name/abuchen/portfolio/datatransfer/csv'
currencies=json.loads(subprocess.check_output([str(java),'-cp',str(classes)+os.pathsep+cp,'CSVOracle','--currencies'],text=True))
print(json.dumps({'currencyCodes':currencies,'cases':json.loads(r.stdout),'provenance':{'engine':'PP0.90.0 CSVPortfolioTransactionExtractor.extract / CSVAccountTransactionExtractor.extract','sourceCommit':'789cbb149c2d891d9c353dbac467a15f91e5890b','executedAt':datetime.datetime.now(datetime.timezone.utc).isoformat(),'coreJarSha256':sha(jar),'compilerSha256':sha(compiler),'harnessSha256':sha(harness),'runnerSha256':sha(__file__),'fixture':fixture.name,'fixtureSha256':sha(fixture),'sourceHashes':{name:sha(source/name) for name in ['CSVPortfolioTransactionExtractor.java','CSVAccountTransactionExtractor.java','BaseCSVExtractor.java','CSVExtractor.java','CSVImporter.java']},'limits':'Actual original extractor/number/date/enum formats and paired results. Explicit row arrays as upstream unit tests; CSV text tokenization, GUI mapping and import actions/commit are not run.'}},ensure_ascii=False,indent=2))
