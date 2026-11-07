#!/usr/bin/env python3
"""Execute original Comdirect extractor on paired public documents; no native code."""
from pathlib import Path
import json
import re
import subprocess

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from reference_cases import ReferenceCase, reference_url, reference_glob

root = Path(__file__).resolve().parents[2]
fixtures = ReferenceCase('pdf/comdirect').directory
reports = []
for tax in sorted(fixtures.glob('comdirect-SteuerbehandlungVonDividende*.txt')):
    number = re.search(r'Dividende(\d+)\.txt$', tax.name).group(1)
    dividend = fixtures / f'comdirect-Dividende{number}.txt'
    if not dividend.exists():
        continue
    names = [dividend.name, tax.name]
    report = json.loads(subprocess.check_output([sys.executable, str(root / 'tools/oracle/run-pdf.py'), 'comdirect', '--combine', str(dividend), str(tax)], text=True))
    reports.append({'inputs': names, 'original': report})
# Independent tax-first case documents the shared security cache's currency choice.
tax = fixtures / 'comdirect-SteuerbehandlungVonDividende11.txt'
dividend = fixtures / 'comdirect-Dividende11.txt'
report = json.loads(subprocess.check_output([sys.executable, str(root / 'tools/oracle/run-pdf.py'), 'comdirect', '--combine', str(tax), str(dividend)], text=True))
reports.append({'inputs': [tax.name, dividend.name], 'original': report})
out = reference_url(('comdirect-batches.pp-0.90.0.json'))
out.write_text(json.dumps({'bank': 'comdirect', 'scenarios': reports}, ensure_ascii=False, indent=2) + '\n')
print(f'{len(reports)} original Comdirect multi-document cases written')
