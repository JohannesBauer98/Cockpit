#!/usr/bin/env python3
"""Record synthetic settlements from the original PP 0.90.0 BuySellModel."""
from datetime import datetime, timezone
import hashlib
import upstream
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

root = Path(__file__).resolve().parents[2]
plugins = upstream.PLUGINS
java = upstream.JAVA
core = plugins / upstream.PIN['jars']['name.abuchen.portfolio']['file']
ui = plugins / upstream.PIN['jars']['name.abuchen.portfolio.ui']['file']
ecj = upstream.COMPILER
harness = root / 'tools/oracle/TradeDialogOracle.java'


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


for path, expected in [
    (core, upstream.CORE_SHA),
    (ui, upstream.PIN['jars']['name.abuchen.portfolio.ui']['sha256']),
    (ecj, upstream.COMPILER_SHA),
]:
    upstream.verify(path, expected)
classpath = os.pathsep.join(map(str, [core, ui] + sorted(
    p for p in plugins.glob('*.jar')
    if not p.name.startswith('name.abuchen.portfolio') and '.nl_' not in p.name)))
with TemporaryDirectory(prefix='pp-trade-dialog-') as classes:
    subprocess.run([str(java), '-jar', str(ecj), '-21', '-cp', classpath, '-d', classes, str(harness)], check=True)
    output = json.loads(subprocess.check_output([str(java), '-cp', classes + os.pathsep + classpath, 'TradeDialogOracle'], text=True))
output['scope'] = 'Synthetic purchase/sale and FX settlements, price rounding, fees and taxes; original BuySellModel, no SWT dialog interactions.'
output['provenance'] = {
    'upstreamCommit': upstream.COMMIT,
    'coreSha256': sha(core), 'uiSha256': sha(ui), 'compilerSha256': sha(ecj),
    'harnessSha256': sha(harness), 'runnerSha256': sha(Path(__file__)),
    'executedAtUTC': datetime.now(timezone.utc).isoformat(),
}
print(json.dumps(output, indent=2))
