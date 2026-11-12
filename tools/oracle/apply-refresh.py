#!/usr/bin/env python3
"""Validate a complete oracle artifact, then rename reports and update case manifests."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

import upstream


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('artifact', type=Path)
    parser.add_argument('--dry-run', action='store_true')
    args = parser.parse_args()
    artifact = args.artifact.resolve()
    report = json.loads((artifact / 'diff.json').read_text())
    pin = upstream.read_pin(artifact / 'upstream.json')
    if not report['complete'] or report['pin'] != pin or any('failure' in x for x in report['results']):
        raise ValueError('Refusing a partial or inconsistent refresh')
    baseline = f'.pp-{upstream.VERSION}.json'
    expected = {str(p.relative_to(upstream.ROOT)) for p in (upstream.ROOT / 'src/reference/cases').rglob('*' + baseline)}
    if len(report['results']) != len(expected) or {x['source'] for x in report['results']} != expected:
        raise ValueError('Artifact does not cover every tracked baseline report')
    changes = []
    for item in report['results']:
        old = (upstream.ROOT / item['source']).resolve()
        new = (upstream.ROOT / item['destination']).resolve()
        data_path = (artifact / item['destination']).resolve()
        if not old.is_relative_to(upstream.ROOT / 'src/reference/cases') or new.parent != old.parent or not data_path.is_relative_to(artifact):
            raise ValueError('Reference path escapes its case')
        if new.name != old.name.replace(baseline, f'.pp-{pin["version"]}.json'):
            raise ValueError('Unexpected reference rename')
        if hashlib.sha256(old.read_bytes()).hexdigest() != item['sourceSha256']:
            raise ValueError('Baseline reference changed since the oracle run')
        data = data_path.read_bytes()
        if hashlib.sha256(data).hexdigest() != item['sha256']:
            raise ValueError('Reference artifact hash differs')
        changes.append((old, new, data))
    print(f'Validated {len(changes)} reference reports for PP {pin["version"]}')
    if args.dry_run:
        return
    for old, new, data in changes:
        if new != old:
            subprocess.run(['git','mv',str(old),str(new)],cwd=upstream.ROOT,check=True)
        new.write_bytes(data)
        manifest = new.parent / 'case.json'
        spec = json.loads(manifest.read_text())
        for key, name in list(spec['files'].items()):
            if name == old.name:
                spec['files'][key] = new.name
        if spec.get('oracle') == old.name:
            spec['oracle'] = new.name
        for alias, key in list(spec.get('legacyPaths', {}).items()):
            if baseline in alias:
                spec['legacyPaths'][alias.replace(baseline, f'.pp-{pin["version"]}.json')] = key
        spec['sha256'].pop(old.name, None)
        spec['sha256'][new.name] = hashlib.sha256(data).hexdigest()
        spec['notes'] = f'Original PP {pin["version"]} reference refresh; review diff.json for changed values.'
        manifest.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + '\n')
    (upstream.ROOT / 'tools/oracle/upstream.json').write_text(json.dumps(pin, indent=2) + '\n')
    subprocess.run([sys.executable,'tools/generate-reference-catalog.py'],cwd=upstream.ROOT,check=True)


if __name__ == '__main__':
    main()
