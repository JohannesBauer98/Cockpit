#!/usr/bin/env python3
"""Regenerate original outputs for the small public native regression corpus."""
from pathlib import Path
from fnmatch import fnmatchcase
import json
import subprocess

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from reference_cases import catalog, reference_url

root = Path(__file__).resolve().parents[2]
for bank in ('traderepublic', 'scalablecapital', 'baaderbank', 'ingdiba', 'dkb', 'comdirect', 'consorsbank', 'sbroker', 'commerzbank', 'postbank', 'fintechgroupbank', 'ibflex'):
    pattern = bank + '-*.txt' if bank != 'ibflex' else 'synthetic-flex*.xml'
    labels = sorted(label for label in catalog()['legacy']
                    if label.startswith('importers/') and fnmatchcase(label.removeprefix('importers/'), pattern))
    files = [reference_url(label) for label in labels]
    if not files:
        raise SystemExit(f'Missing public regression fixtures for {bank}.')
    report = json.loads(subprocess.check_output([sys.executable, str(root / 'tools/oracle/run-pdf.py'), bank, *map(str, files)], text=True))
    if any(case['errors'] or any(tx.get('failure') for tx in case['transactions']) for case in report['cases']):
        raise SystemExit(f'Original parser failed for {bank}. Preserved the existing reference.')
    # Shared inputs keep their original oracle case labels even when their physical
    # filenames come from the complete upstream corpus.
    legacy_names = {path.name: Path(label).name for label, path in zip(labels, files)}
    for case in report['cases']:
        case['file'] = legacy_names[case['file']]
    for fixture in report['provenance']['fixtures']:
        fixture['file'] = legacy_names[fixture['file']]
    (reference_url((bank + '.pp-0.90.0.json'))).write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
    print(f'{bank}: {len(files)} Original-Fixtures')
