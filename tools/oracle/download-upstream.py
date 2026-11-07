#!/usr/bin/env python3
"""Download original Linux PP plugins and a hash-verified ECJ into work/ only."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import tarfile
import urllib.request

import upstream


def download(url, path):
    if not url.startswith(('https://github.com/portfolio-performance/portfolio/releases/download/',
                           'https://repo.maven.apache.org/maven2/org/eclipse/jdt/ecj/')):
        raise ValueError('Unapproved toolchain download origin')
    with urllib.request.urlopen(url, timeout=120) as response, path.open('wb') as handle:
        total = 0
        while chunk := response.read(1024 * 1024):
            total += len(chunk)
            if total > 1500 * 1024 * 1024:
                raise ValueError('Oversized upstream archive')
            handle.write(chunk)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--version', required=True)
    parser.add_argument('--tag', help='Exact upstream release tag (defaults to the version)')
    parser.add_argument('--commit', required=True)
    parser.add_argument('--output', type=Path, default=upstream.ROOT / 'work/upstream/toolchain')
    args = parser.parse_args()
    if not re.fullmatch(r'\d+\.\d+\.\d+', args.version) or not re.fullmatch(r'[a-f0-9]{40}', args.commit):
        parser.error('Expected stable version and full source SHA')
    tag = args.tag or args.version
    if not re.fullmatch(r'v?\d+\.\d+\.\d+', tag) or tag.removeprefix('v') != args.version:
        parser.error('The release tag must match the requested version')
    args.output.mkdir(parents=True, exist_ok=True)
    archive = args.output / 'pp.tar.gz'
    download(f'https://github.com/portfolio-performance/portfolio/releases/download/{tag}/PortfolioPerformance-{args.version}-linux.gtk.x86_64.tar.gz', archive)
    plugins = args.output / 'plugins'
    plugins.mkdir(exist_ok=True)
    hashes = {}
    # Read only flat plugin JAR bytes, without extracting executable paths/symlinks.
    with tarfile.open(archive) as source:
        for item in source:
            path = Path(item.name)
            if not item.isfile() or path.suffix != '.jar' or path.parent.name != 'plugins':
                continue
            if item.size > 100 * 1024 * 1024 or path.name in hashes:
                raise ValueError('Oversized or duplicate plugin JAR')
            data = source.extractfile(item).read()
            (plugins / path.name).write_bytes(data)
            hashes[path.name] = hashlib.sha256(data).hexdigest()
    pin = json.loads(json.dumps(upstream.PIN))
    pin.update(version=args.version, sourceCommit=args.commit, autoGo=False)
    for key, pattern in [('name.abuchen.portfolio',f'name.abuchen.portfolio_{args.version}.jar'),
                         ('name.abuchen.portfolio.ui',f'name.abuchen.portfolio.ui_{args.version}.jar'),
                         ('swtChart','org.eclipse.swtchart_*.jar'),('swtCocoa','org.eclipse.swt.gtk.linux.x86_64_*.jar')]:
        matches = sorted(plugins.glob(pattern))
        if len(matches) != 1:
            raise ValueError(f'Expected exactly one {pattern}')
        file = matches[0].name
        if args.version == upstream.VERSION and key != 'swtCocoa' and hashes[file] != upstream.PIN['jars'][key]['sha256']:
            raise ValueError(f'Baseline portable JAR differs: {file}')
        pin['jars'][key] = {'file':file, 'sha256':hashes[file]}
    compiler = args.output / f'ecj-{pin["compiler"]["version"]}.jar'
    download(pin['compiler']['url'], compiler)
    upstream.verify(compiler, pin['compiler']['sha256'])
    (args.output / 'upstream.json').write_text(json.dumps(pin, indent=2) + '\n')
    (args.output / 'classpath.json').write_text(json.dumps(hashes, indent=2) + '\n')
    print(f'Prepared {len(hashes)} original plugin JARs under {args.output}')


if __name__ == '__main__':
    main()
