"""Manifest-based reference lookup for independent PP runners and tooling."""
import json
from functools import lru_cache
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]


class ReferenceCase:
    def __init__(self,id):
        self.id=id
        self.directory=ROOT/'reference/cases'/id
        if self.directory.resolve().parent.parent != (ROOT/'reference/cases').resolve():
            raise ValueError(f'Invalid case ID: {id}')
        self.spec=json.loads((self.directory/'case.json').read_text())
        if self.spec['id']!=id:raise ValueError(f'Case ID mismatch: {id}')

    def file(self,key):
        path=(self.directory/self.spec['files'][key]).resolve()
        if not path.is_relative_to(self.directory.resolve()):
            raise ValueError(f'Artifact escapes case: {self.id}/{key}')
        return path

    @property
    def oracle(self):return self.directory/self.spec['oracle']


@lru_cache(maxsize=1)
def catalog():
    return json.loads((ROOT/'reference/cases/catalog.json').read_text())


def reference_url(logical_path):
    logical_path=str(logical_path).removeprefix('reference/')
    if logical_path=='synthetic.xml':return ROOT/'reference/synthetic.xml'
    if Path(logical_path).is_absolute():return Path(logical_path)
    if not (ROOT/'reference/cases/catalog.json').is_file():return ROOT/'reference'/logical_path
    entry=catalog()['legacy'][logical_path]
    return ReferenceCase(entry['case']).file(entry['key'])


def reference_glob(prefix, pattern):
    import fnmatch
    if not (ROOT/'reference/cases/catalog.json').is_file():
        return sorted((ROOT/'reference'/prefix).glob(pattern))
    prefix=prefix.rstrip('/')+'/'
    return sorted(reference_url(path) for path in catalog()['legacy']
                  if path.startswith(prefix) and fnmatch.fnmatchcase(path[len(prefix):],pattern))
