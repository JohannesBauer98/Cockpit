#!/usr/bin/env python3
"""Regenerate original outputs for the small public native regression corpus."""
from pathlib import Path
import json
import subprocess

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from reference_cases import ReferenceCase, reference_url, reference_glob

root = Path(__file__).resolve().parents[2]
for bank in ('traderepublic', 'scalablecapital', 'baaderbank', 'ingdiba', 'dkb', 'comdirect', 'consorsbank', 'sbroker', 'commerzbank', 'postbank', 'fintechgroupbank', 'ibflex'):
    files = reference_glob('importers', bank + '-*.txt') if bank != 'ibflex' else reference_glob('importers', 'synthetic-flex*.xml')
    report = json.loads(subprocess.check_output([sys.executable, str(root / 'tools/oracle/run-pdf.py'), bank, *map(str, files)], text=True))
    if any(case['errors'] or any(tx.get('failure') for tx in case['transactions']) for case in report['cases']):
        raise SystemExit(f'Original parser failed for {bank}. Preserved the existing reference.')
    (reference_url((bank + '.pp-0.90.0.json'))).write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
    print(f'{bank}: {len(files)} Original-Fixtures')
