#!/usr/bin/env python3
"""Prepare immutable upstream diffs as untrusted analysis input."""
import fnmatch
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[2]
target = json.loads((ROOT / 'work/upstream/target.json').read_text())
folder = ROOT / 'work/upstream/source'
subprocess.run(['git','clone','--filter=blob:none','--no-checkout','https://github.com/portfolio-performance/portfolio.git',str(folder)],check=True)
old, new = target['oldCommit'], target['newCommit']
def git(*args):
    return subprocess.check_output(['git','-C',str(folder),*args],text=True)
for suffix, args in [('names',['--name-status']),('stat',['--stat'])]:
    (ROOT / f'work/upstream/{suffix}.txt').write_text(git('diff',*args,f'{old}..{new}'))
mapping = json.loads((ROOT / '.github/factory/upstream-map.yml').read_text())
paths = git('diff','--name-only',f'{old}..{new}').splitlines()
groups = {}
for path in paths:
    # A file may inform several modules (e.g. UI report behavior + calculations).
    matches = [area for pattern,area in mapping.items() if pattern!='*' and fnmatch.fnmatchcase(path,pattern)]
    for area in matches or [mapping['*']]:
        groups.setdefault(area,[]).append(path)
index = []
for number,(area,files) in enumerate(sorted(groups.items())):
    name=f'area-{number}.diff'
    (ROOT/'work/upstream'/name).write_text(git('diff',f'{old}..{new}','--',*files))
    index.append({'area':area,'paths':files,'diff':name})
(ROOT/'work/upstream/areas.json').write_text(json.dumps(index,indent=2)+'\n')
