#!/usr/bin/env python3
"""Execute the pinned original PP search parsers and Security creation offline."""
import upstream
from pathlib import Path
import argparse,datetime,hashlib,json,os,subprocess,sys,tempfile
root=Path(__file__).resolve().parents[2]
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('source',type=Path)
args=parser.parse_args()
source=args.source.resolve()
plugins=upstream.PLUGINS
java_home=upstream.JAVA_HOME
compiler=upstream.COMPILER
core=plugins/upstream.PIN["jars"]['name.abuchen.portfolio']["file"]
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
expected_core=upstream.PIN["jars"]['name.abuchen.portfolio']["sha256"]
expected_compiler=upstream.COMPILER_SHA
if not core.exists() or sha(core)!=expected_core or not compiler.exists() or sha(compiler)!=expected_compiler:
    sys.exit('The pinned Portfolio Performance JAR or compiler is missing or has a different checksum.')
classpath=os.pathsep.join(map(str,[core]+sorted(p for p in plugins.glob('*.jar') if not p.name.startswith('name.abuchen.portfolio_'))))
harness=root/'tools/oracle/SearchProviderOracle.java'
java=str(upstream.JAVA)
with tempfile.TemporaryDirectory(prefix='pp-search-oracle-') as classes:
    compile_result=subprocess.run([java,'-jar',str(compiler),'-21','-cp',classpath,'-d',classes,str(harness)],capture_output=True,text=True)
    if compile_result.returncode:
        sys.exit(compile_result.stderr or compile_result.stdout)
    output=json.loads(subprocess.check_output([java,'-cp',os.pathsep.join([classes,classpath]),'SearchProviderOracle',str(source)],text=True))
output['provenance']={'engine':'Portfolio Performance','version':upstream.VERSION,'sourceCommit':upstream.COMMIT,'coreJarSha256':expected_core,'compilerSha256':expected_compiler,'inputSha256':sha(source),'harnessSha256':sha(harness),'executedAt':datetime.datetime.now(datetime.timezone.utc).isoformat()}
print(json.dumps(output,ensure_ascii=False,indent=2))
