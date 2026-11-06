#!/usr/bin/env python3
"""Execute the original PP parsers for the pinned public native-test corpus.

Development only: requires Python, PP 0.90.0 and the checked ECJ JAR.
The native application has no dependency on this toolchain.
"""
from pathlib import Path
import json
import subprocess
import sys

root = Path(__file__).resolve().parents[2]
source = root / 'work/pp-0.90.0/name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf'
reports = []
for bank in ('traderepublic', 'scalablecapital', 'baaderbank', 'ingdiba', 'dkb', 'comdirect', 'consorsbank', 'sbroker', 'commerzbank', 'postbank', 'fintechgroupbank', 'n26bankag', 'deutschebank'):
    files = sorted(p for p in (source / bank).glob('*.txt') if bank in ('traderepublic', 'postbank', 'fintechgroupbank', 'n26bankag', 'deutschebank') or p.name.startswith(('Kauf', 'Verkauf', 'Sparplan', 'Dividende')))
    if not files:
        raise SystemExit(f'Fehlendes Tag-0.90.0-Fixture-Verzeichnis: {source / bank}')
    extractor = 'n26' if bank == 'n26bankag' else bank
    result = subprocess.run([sys.executable, str(root / 'tools/oracle/run-pdf.py'), extractor, *map(str, files)], check=True, capture_output=True, text=True)
    report = json.loads(result.stdout)
    report['bank'] = bank
    reports.append(report)
output = root / '.local/oracle/native-pdf-corpus-values.json'
output.parent.mkdir(parents=True, exist_ok=True)
output.write_text(json.dumps(reports, ensure_ascii=False, indent=2) + '\n')
print(f'Originalwerte für {sum(len(r["cases"]) for r in reports)} öffentliche Fixtures erzeugt: {output}')
