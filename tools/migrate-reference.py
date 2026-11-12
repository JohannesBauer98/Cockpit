#!/usr/bin/env python3
"""Apply the reviewed reference layout without modifying original artifact bytes."""
import argparse
import hashlib
import json
import subprocess
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def apply(plan, move=False):
    groups = defaultdict(list)
    missing=[]
    tracked=set(filter(None,subprocess.check_output(['git','ls-files','-z','reference'],cwd=ROOT).decode().split('\0')))
    for source in sorted(tracked):
        if source.startswith('reference/cases/') or source.endswith('.md') and source.count('/')==1 or source=='reference/synthetic.xml':
            continue
        if source not in plan['moves']:
            missing.append(source)
    if missing:
        raise SystemExit('Unassigned references; add an explicit layout entry:\n'+'\n'.join(missing))
    for source,target in plan['moves'].items():
        source_path,target_path=ROOT/source,ROOT/target
        if not source_path.exists():
            if target_path.is_file():continue
            raise SystemExit(f'Missing migration source: {source}')
        if not target.startswith('src/reference/cases/'):
            if move:
                target_path.parent.mkdir(parents=True,exist_ok=True)
                subprocess.run(['git','mv',source,target],cwd=ROOT,check=True)
            continue
        relative=Path(target).relative_to('src/reference/cases')
        case='/'.join(relative.parts[:2]);file='/'.join(relative.parts[2:])
        groups[case].append((source,target,file,digest(source_path)))
    if not move:
        print(f"Reviewed layout: {len(plan['moves'])} moves, {len(groups)} cases.")
        return
    for case,items in sorted(groups.items()):
        directory=ROOT/'src/reference/cases'/case
        inputs=[];oracles=[];comparisons=[];files={};legacy={};hashes={}
        for source,target,file,sha in items:
            target_path=ROOT/target;target_path.parent.mkdir(parents=True,exist_ok=True)
            subprocess.run(['git','mv',source,target],cwd=ROOT,check=True)
            if digest(target_path)!=sha:raise SystemExit(f'Fixture bytes changed: {source}')
            if file.endswith('.pp-0.90.0.json'):
                kind='oracle';name=file.removesuffix('.pp-0.90.0.json');oracles.append(file)
            elif file.endswith('.comparison.json'):
                kind='comparison';name=file.removesuffix('.comparison.json');comparisons.append(file)
            elif file.endswith(('.txt','.csv','.xml')):
                kind='input';name=str(Path(file).with_suffix(''));inputs.append(file)
            else:
                kind='metadata';name=file
            key=kind+'/'+name
            if key in files:raise SystemExit(f'Duplicate logical asset: {case}/{key}')
            files[key]=file;legacy[source.removeprefix('reference/')]=key;hashes[file]=sha
        spec=dict(id=case,module=plan['cases'][case]['module'],suite=plan['cases'][case]['suite'],
                  inputs=inputs,oracle=oracles[0] if oracles else None,
                  comparison=comparisons[0] if comparisons else None,status='historical',
                  notes='Relocated without changing source bytes or historical verification scope. See artifact provenance and notices.',
                  files=files,legacyPaths=legacy,sha256=hashes)
        (directory/'case.json').write_text(json.dumps(spec,indent=2,ensure_ascii=False)+'\n')
    print(f"Moved {len(plan['moves'])} references without changing artifact bytes.")


def verify(plan):
    import io
    import tarfile
    archive=subprocess.check_output(['git','archive',plan['source_commit'],'reference'],cwd=ROOT)
    with tarfile.open(fileobj=io.BytesIO(archive)) as tar:
        originals={member.name:hashlib.sha256(tar.extractfile(member).read()).hexdigest()
                   for member in tar.getmembers() if member.isfile()}
    revisions=plan.get('revisions',{})
    if set(revisions)-set(plan['moves']):
        raise SystemExit('Revised artifacts must belong to the original migration.')
    changed=[]
    for source,target in plan['moves'].items():
        revision=revisions.get(source)
        expected=originals[source]
        if revision:
            if revision['sourceSha256']!=expected:
                raise SystemExit(f'Revised artifact has a different original snapshot: {source}')
            expected=revision['targetSha256']
        if not (ROOT/target).is_file() or digest(ROOT/target)!=expected:
            changed.append(source)
    if changed:raise SystemExit('Moved artifacts differ from the original snapshot:\n'+'\n'.join(changed))
    print(f"Verified {len(plan['moves'])} artifact destinations: {len(plan['moves'])-len(revisions)} original byte matches and {len(revisions)} explicitly pinned revisions.")


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--layout',type=Path,default=Path(__file__).with_name('reference-layout.json'))
    parser.add_argument('--apply',action='store_true')
    parser.add_argument('--verify',action='store_true')
    args=parser.parse_args()
    plan=json.loads(args.layout.read_text())
    if args.verify:verify(plan)
    else:apply(plan,args.apply)
