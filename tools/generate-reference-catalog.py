#!/usr/bin/env python3
"""Validate case ownership, artifact integrity and registered checks; generate lookups."""
import argparse
import hashlib
import json
import re
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]


def generate(check=False, refresh=False):
    directory=ROOT/'src/reference/cases'
    suites=set()
    for path in (ROOT/'tests/Checks').rglob('*.swift'):
        suites.update(re.findall(r'static let name = "([^"]+)"',path.read_text()))
    legacy={};ids=[];owned=set()
    for manifest in sorted(directory.glob('*/*/case.json')):
        spec=json.loads(manifest.read_text());case=spec['id']
        if manifest.parent!=directory/case or case in ids:raise SystemExit(f'Invalid or duplicate case ID: {manifest}')
        if spec['suite'] not in suites:raise SystemExit(f'Unknown check suite: {case}: {spec["suite"]}')
        ids.append(case);owned.add(manifest)
        listed=set(spec['files'].values())
        if refresh:
            spec['sha256']={file:hashlib.sha256((manifest.parent/file).read_bytes()).hexdigest() for file in sorted(listed)}
            manifest.write_text(json.dumps(spec,indent=2,ensure_ascii=False)+'\n')
        referenced=set(spec['inputs'])|{p for p in [spec['oracle'],spec['comparison']] if p}
        if not referenced.issubset(listed):raise SystemExit(f'Unlisted case artifact: {case}')
        for file in listed:
            path=(manifest.parent/file).resolve()
            if not path.is_relative_to(manifest.parent.resolve()) or not path.is_file():raise SystemExit(f'Missing or unsafe artifact: {case}/{file}')
            if spec.get('sha256',{}).get(file)!=hashlib.sha256(path.read_bytes()).hexdigest():raise SystemExit(f'Artifact checksum changed: {case}/{file}')
            owned.add(path)
        for old,key in spec.get('legacyPaths',{}).items():
            if old in legacy or key not in spec['files']:raise SystemExit(f'Invalid or duplicate legacy alias: {old}')
            legacy[old]={'case':case,'key':key}
    extras={p.resolve() for p in directory.rglob('*') if p.is_file() and p.name!='catalog.json'}-{p.resolve() for p in owned}
    if extras:raise SystemExit('Files without a case manifest:\n'+'\n'.join(str(p) for p in sorted(extras)))
    output=json.dumps({'version':1,'cases':ids,'legacy':legacy},indent=2,ensure_ascii=False)+'\n'
    target=directory/'catalog.json'
    if not target.exists() or target.read_text()!=output:
        if check:raise SystemExit('Stale reference catalog; run python3 tools/generate-reference-catalog.py')
        target.write_text(output)
    print(f'Validated {len(ids)} reference cases and {len(legacy)} preserved artifacts.')


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check',action='store_true')
    parser.add_argument('--refresh-hashes',action='store_true',help='Explicitly accept regenerated artifact bytes into case manifests')
    args=parser.parse_args()
    if args.check and args.refresh_hashes:parser.error('--check cannot refresh hashes')
    generate(args.check,args.refresh_hashes)
