#!/usr/bin/env python3
"""Create an isolated factory work package from a repository template."""
import argparse
import hashlib
import json
import re
import shutil
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]


def create(template,name,module,suite):
    if not re.fullmatch(r'[A-Za-z][A-Za-z0-9_-]*(?:/[A-Za-z][A-Za-z0-9_-]*)*',name):
        raise ValueError('Use a safe logical name without spaces or traversal components.')
    targets={'case':ROOT/'reference/cases'/name,
             'pdf-adapter':ROOT/'native/Shared/Importers/PDF'/name,
             'feature':ROOT/'native/macOS/CockpitApp/Features'/name}
    source=ROOT/'factory/templates'/template
    if template not in targets or not source.is_dir():raise ValueError(f'Unknown template: {template}')
    target=targets[template]
    if target.exists():raise ValueError(f'Work package already exists: {target}')
    if template=='case' and len(Path(name).parts)!=2:raise ValueError('Case names use domain/case-id.')
    if template=='feature' and not re.fullmatch(r'[A-Z][A-Za-z0-9]*',name):
        raise ValueError('Feature names use a single PascalCase Swift identifier.')
    shutil.copytree(source,target)
    kind=''.join(part[:1].upper()+part[1:] for part in re.split(r'[-_]',name.split('/')[-1]))
    values={'{{NAME}}':name,'{{TYPE}}':kind,'{{MODULE}}':module,'{{SUITE}}':suite}
    for path in sorted(target.rglob('*')):
        if path.is_file():
            text=path.read_text()
            for a,b in values.items():text=text.replace(a,b)
            path.write_text(text)
        if '{{TYPE}}' in path.name:path.rename(path.with_name(path.name.replace('{{TYPE}}',values['{{TYPE}}'])))
    if template=='feature':
        checks=ROOT/'native/macOS/ViewChecks'/kind
        if checks.exists():
            shutil.rmtree(target)
            raise ValueError('The feature smoke work package already exists.')
        checks.mkdir(parents=True)
        shutil.move(target/'Smoke.swift.template', checks/(kind+'Smoke.swift'))
    case_target=target if template=='case' else None
    if template=='pdf-adapter':
        checks=ROOT/'native/Checks/IO/PDF/Adapters'/name
        case_target=ROOT/'reference/cases/pdf'/name
        if checks.exists() or case_target.exists():
            shutil.rmtree(target)
            raise ValueError('The check or reference work package already exists.')
        checks.mkdir(parents=True)
        case_target.mkdir(parents=True)
        shutil.move(target/'CheckSuite.swift.template', checks/(kind+'Checks.swift'))
        shutil.move(target/'case.json.template', case_target/'case.json')
        shutil.move(target/'input.txt.template', case_target/'input.txt')
    if case_target is not None:
        manifest=case_target/'case.json';spec=json.loads(manifest.read_text())
        if (case_target/'AGENTS.md').is_file():spec['files']['metadata/guide']='AGENTS.md'
        spec['sha256']={file:hashlib.sha256((case_target/file).read_bytes()).hexdigest() for file in spec['files'].values()}
        manifest.write_text(json.dumps(spec,indent=2)+'\n')
    return target


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('template',choices=['case','pdf-adapter','feature'])
    parser.add_argument('name')
    parser.add_argument('--module')
    parser.add_argument('--suite')
    args=parser.parse_args()
    if args.template!='feature' and (not args.module or not args.suite):
        parser.error('--module and --suite are required for cases and PDF adapters.')
    try:print(create(args.template,args.name,args.module or 'app.'+args.name.lower(),args.suite or 'view.'+args.name.lower()).relative_to(ROOT))
    except ValueError as error:parser.error(str(error))
