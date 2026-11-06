#!/usr/bin/env python3
"""Execute original PP bank parsers; development only, no app dependency."""
from pathlib import Path
import datetime
import hashlib
import json
import os
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[2]
plugins = Path(os.environ.get('PP_PLUGINS', '/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins'))
java_home = Path(os.environ.get('JAVA_HOME', str(plugins / 'name.abuchen.zulu.jre.macosx.aarch64_21.0.5/jre/Contents/Home')))
compiler = Path(os.environ.get('PP_ECJ', str(root / '.local/oracle/ecj-3.39.0.jar')))
core = plugins / 'name.abuchen.portfolio_0.90.0.jar'
harness = root / 'tools/oracle/PdfOracle.java'
sha256 = lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
expected = '01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948'
if len(sys.argv) < 3:
    sys.exit('Aufruf: python3 tools/oracle/run-pdf.py <Bank> <Textdateien...>')
bank = sys.argv[1]
combined = '--combine' in sys.argv[2:]
files = [Path(p).resolve() for p in sys.argv[2:] if p != '--combine']
if not files:
    sys.exit('Mindestens eine Textdatei erforderlich.')
if not compiler.exists() or sha256(compiler) != expected:
    sys.exit('Der geprüfte ECJ-Compiler3.39.0 fehlt oder die SHA256-Prüfsumme stimmt nicht.')
expected_core = json.loads((root / 'reference/fintechgroupbank.pp-0.90.0.json').read_text())['provenance']['coreJarSha256']
if not core.is_file() or sha256(core) != expected_core:
    sys.exit('Das installierte PP-0.90.0-Core-JAR stimmt nicht mit der gepinnten Referenz überein.')
classpath = os.pathsep.join(map(str, [core] + sorted(p for p in plugins.glob('*.jar') if not p.name.startswith('name.abuchen.portfolio_'))))
java = str(java_home / 'bin/java')
harness_hash = sha256(harness)
# Every bank uses the same harness. Rebuild only when the pinned compiler, source or classpath changes.
cache_key = hashlib.sha256('\n'.join([harness_hash, expected, expected_core, classpath]).encode()).hexdigest()
classes = root / '.local/oracle/pdf-classes' / cache_key
if not (classes / 'PdfOracle.class').is_file():
    classes.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=classes.parent) as temporary:
        compiled = Path(temporary) / 'compiled'
        compiled.mkdir()
        build = subprocess.run(
            [java, '-jar', str(compiler), '-21', '-cp', classpath, '-d', str(compiled), str(harness)],
            capture_output=True, text=True,
        )
        if build.returncode:
            sys.exit(build.stderr or build.stdout)
        try:
            compiled.rename(classes)
        except OSError:
            # A concurrent invocation may have published the identical build.
            if not (classes / 'PdfOracle.class').is_file():
                raise
cases = json.loads(subprocess.check_output([java, '-cp', os.pathsep.join([str(classes), classpath]), 'PdfOracle', bank, *(['--combine'] if combined else []), *map(str, files)], text=True))
print(json.dumps({'bank': bank, 'cases': cases, 'provenance': {'existingSecurity': {'isin': os.environ.get('PP_PDF_SECURITY_ISIN'), 'currency': os.environ.get('PP_PDF_SECURITY_CURRENCY')}, 'engine': 'Portfolio Performance', 'version': '0.90.0', 'sourceCommit': '789cbb149c2d891d9c353dbac467a15f91e5890b', 'coreJarSha256': expected_core, 'harnessSha256': harness_hash, 'compilerSha256': expected, 'textDecoding': 'PP CSV extractor reads original bytes' if bank.endswith('-csv') else 'UTF-8 replacement matching PP loadTestCase Scanner; original bytes hashed', 'fixtures': [{'file': p.name, 'sha256': sha256(p)} for p in files], 'executedAt': datetime.datetime.now(datetime.timezone.utc).isoformat()}}, ensure_ascii=False, indent=2))
