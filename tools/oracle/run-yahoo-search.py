#!/usr/bin/env python3
"""Execute unchanged PP provider parsers with a fixture-only HTTP class on an isolated classpath."""
import upstream
from pathlib import Path
import argparse
import datetime
import hashlib
import json
import os
import subprocess
import sys
import tempfile
import zipfile

root = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('source', type=Path)
args = parser.parse_args()
source = args.source.resolve()
plugins = upstream.PLUGINS
java_home = upstream.JAVA_HOME
compiler = upstream.COMPILER
core = plugins / upstream.PIN["jars"]['name.abuchen.portfolio']["file"]
harness = root / 'tools/oracle/YahooSearchOracle.java'
transport = root / 'tools/oracle/yahoo-http-fixture/WebAccess.java'
sha256 = lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
compiler_hash = upstream.COMPILER_SHA
core_hash = upstream.PIN["jars"]['name.abuchen.portfolio']["sha256"]
if not compiler.exists() or sha256(compiler) != compiler_hash or not core.exists() or sha256(core) != core_hash:
    sys.exit('The pinned Portfolio Performance JAR or ECJ compiler is missing or has a different checksum.')
classpath = os.pathsep.join(map(str, [core] + sorted(p for p in plugins.glob('*.jar') if not p.name.startswith('name.abuchen.portfolio_'))))
java = str(upstream.JAVA)
with tempfile.TemporaryDirectory(prefix='pp-provider-fixture-') as classes:
    subprocess.run([java, '-jar', str(compiler), '-21', '-cp', classpath, '-d', classes, str(harness), str(transport)], check=True, capture_output=True, text=True)
    # Signed and unsigned classes cannot share a Java package. Copy the helper's exact
    # original bytes into the isolated fixture classpath; do not modify the installed JAR.
    helper_hashes = {}
    with zipfile.ZipFile(core) as archive:
        for name in ['OnlineHelper', 'TextUtil']:
            helper = 'name/abuchen/portfolio/util/' + name + '.class'
            helper_bytes = archive.read(helper)
            helper_target = Path(classes) / helper
            helper_target.parent.mkdir(parents=True, exist_ok=True)
            helper_target.write_bytes(helper_bytes)
            helper_hashes[helper] = hashlib.sha256(helper_bytes).hexdigest()
    output = json.loads(subprocess.check_output([java, '-cp', os.pathsep.join([classes, classpath]), 'YahooSearchOracle', str(source)], text=True))
output['provenance'] = {
    'engine': 'Portfolio Performance', 'version': upstream.VERSION,
    'sourceCommit': upstream.COMMIT,
    'coreJarSha256': core_hash, 'inputSha256': sha256(source),
    'harnessSha256': sha256(harness), 'transportFixtureSha256': sha256(transport),
    'originalHelperBytecodeSha256': helper_hashes,
    'compilerSha256': compiler_hash, 'executedAt': datetime.datetime.now(datetime.timezone.utc).isoformat(),
}
print(json.dumps(output, ensure_ascii=False, indent=2))
if output['errors']:
    sys.exit(1)
