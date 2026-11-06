#!/usr/bin/env python3
"""Execute the pinned original PP search parsers and Security creation offline."""
from pathlib import Path
import argparse,datetime,hashlib,json,os,subprocess,sys,tempfile
root=Path(__file__).resolve().parents[2]
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('source',type=Path)
args=parser.parse_args()
source=args.source.resolve()
plugins=Path(os.environ.get('PP_PLUGINS','/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins'))
java_home=Path(os.environ.get('JAVA_HOME',str(plugins/'name.abuchen.zulu.jre.macosx.aarch64_21.0.5/jre/Contents/Home')))
compiler=Path(os.environ.get('PP_ECJ',str(root/'.local/oracle/ecj-3.39.0.jar')))
core=plugins/'name.abuchen.portfolio_0.90.0.jar'
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
expected_core='0b261b31c829ff4fff9c6fcbfe8bdf0cb93d517e9396684ad891589238c7cec8'
expected_compiler='01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948'
if not core.exists() or sha(core)!=expected_core or not compiler.exists() or sha(compiler)!=expected_compiler:
    sys.exit('The pinned Portfolio Performance JAR or compiler is missing or has a different checksum.')
classpath=os.pathsep.join(map(str,[core]+sorted(p for p in plugins.glob('*.jar') if not p.name.startswith('name.abuchen.portfolio_'))))
harness=root/'tools/oracle/SearchProviderOracle.java'
java=str(java_home/'bin/java')
with tempfile.TemporaryDirectory(prefix='pp-search-oracle-') as classes:
    compile_result=subprocess.run([java,'-jar',str(compiler),'-21','-cp',classpath,'-d',classes,str(harness)],capture_output=True,text=True)
    if compile_result.returncode:
        sys.exit(compile_result.stderr or compile_result.stdout)
    output=json.loads(subprocess.check_output([java,'-cp',os.pathsep.join([classes,classpath]),'SearchProviderOracle',str(source)],text=True))
output['provenance']={'engine':'Portfolio Performance','version':'0.90.0','sourceCommit':'789cbb149c2d891d9c353dbac467a15f91e5890b','coreJarSha256':expected_core,'compilerSha256':expected_compiler,'inputSha256':sha(source),'harnessSha256':sha(harness),'executedAt':datetime.datetime.now(datetime.timezone.utc).isoformat()}
print(json.dumps(output,ensure_ascii=False,indent=2))
