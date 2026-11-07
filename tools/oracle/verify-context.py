#!/usr/bin/env python3
"""Bind an oracle artifact to a live authorized tracking issue and target."""
import argparse
import json
from pathlib import Path
import upstream

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('artifact', type=Path)
parser.add_argument('--issue', type=int, required=True)
parser.add_argument('--commit', required=True)
args = parser.parse_args()
context = json.loads((args.artifact / 'context.json').read_text())
report = json.loads((args.artifact / 'diff.json').read_text())
if context['issue'] != args.issue or context['target']['newCommit'] != args.commit or context['baseline'] != upstream.PIN:
    raise SystemExit('Oracle context differs from the authorized issue, target or baseline')
if not report['complete'] or report['pin']['sourceCommit'] != args.commit or any('failure' in x for x in report['results']):
    raise SystemExit('Oracle artifact is incomplete or belongs to a different source commit')
print('Oracle issue, target, baseline and completeness verified.')
