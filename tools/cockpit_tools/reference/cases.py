"""Manifest-based reference lookup for independent PP runners and tooling."""
import json
from functools import lru_cache
from pathlib import Path

from .. import ROOT


class ReferenceCase:
    def __init__(self,id):
        self.id=id
        self.directory=ROOT/'src/reference/cases'/id
        if self.directory.resolve().parent.parent != (ROOT/'src/reference/cases').resolve():
            raise ValueError(f'Invalid case ID: {id}')
        self.spec=json.loads((self.directory/'case.json').read_text())
        if self.spec['id']!=id:raise ValueError(f'Case ID mismatch: {id}')

    def file(self,key):
        path=(self.directory/self.spec['files'][key]).resolve()
        if not path.is_relative_to(self.directory.resolve()):
            raise ValueError(f'Artifact escapes case: {self.id}/{key}')
        return path

    def refresh_hashes(self):
        import hashlib
        self.spec['sha256']={file:hashlib.sha256((self.directory/file).read_bytes()).hexdigest()
                             for file in sorted(self.spec['files'].values())}
        (self.directory/'case.json').write_text(json.dumps(self.spec,indent=2,ensure_ascii=False)+'\n')

    @property
    def oracle(self):return self.directory/self.spec['oracle']


@lru_cache(maxsize=1)
def catalog():
    return json.loads((ROOT/'src/reference/cases/catalog.json').read_text())


def reference_url(logical_path):
    logical_path=str(logical_path).removeprefix('src/').removeprefix('reference/')
    if logical_path in ('synthetic.xml', 'fixtures/synthetic.xml'):return ROOT/'src/reference/fixtures/synthetic.xml'
    if Path(logical_path).is_absolute():return Path(logical_path)
    if not (ROOT/'src/reference/cases/catalog.json').is_file():return ROOT/'src/reference'/logical_path
    entries=catalog()['legacy']
    if logical_path in entries:
        entry=entries[logical_path]
        return ReferenceCase(entry['case']).file(entry['key'])
    prefix=logical_path.rstrip('/')+'/'
    folders=set()
    for label,entry in entries.items():
        if label.startswith(prefix):
            path=ReferenceCase(entry['case']).file(entry['key'])
            for _ in Path(label[len(prefix):]).parts:path=path.parent
            folders.add(path)
    if len(folders)!=1:raise KeyError(logical_path)
    return folders.pop()


def reference_glob(prefix, pattern):
    import fnmatch
    if not (ROOT/'src/reference/cases/catalog.json').is_file():
        return sorted((ROOT/'src/reference'/prefix).glob(pattern))
    prefix=prefix.rstrip('/')+'/'
    return sorted(reference_url(path) for path in catalog()['legacy']
                  if path.startswith(prefix) and fnmatch.fnmatchcase(path[len(prefix):],pattern))
