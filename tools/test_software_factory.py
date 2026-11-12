"""Toolchain and reference artifact boundary regressions."""
import importlib.util
import json
from pathlib import Path
import sys
import tempfile
import unittest
import hashlib
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools/oracle'))
import upstream
spec = importlib.util.spec_from_file_location('refresh', ROOT / 'tools/oracle/refresh.py')
refresh = importlib.util.module_from_spec(spec)
spec.loader.exec_module(refresh)


class SoftwareFactoryTests(unittest.TestCase):
    def test_pin_rejects_path_injection_and_invalid_hash(self):
        with tempfile.TemporaryDirectory() as tmp:
            path=Path(tmp)/'pin.json'
            for mutate in [lambda p:p.update(sourceCommit='main'),
                           lambda p:p.update(repository='attacker/portfolio'),
                           lambda p:p['jars']['name.abuchen.portfolio'].update(file='name.abuchen.portfolio_0.1.0.jar'),
                           lambda p:p['jars']['name.abuchen.portfolio'].update(file='../../secret.jar'),
                           lambda p:p['compiler'].update(sha256='unverified'),
                           lambda p:p.update(autoGo='true')]:
                value=json.loads(json.dumps(upstream.PIN)); mutate(value)
                path.write_text(json.dumps(value))
                with self.assertRaises(ValueError):upstream.read_pin(path)

    def test_original_values_and_schema_changes_remain_visible(self):
        before={'amount':'100','provenance':{'executedAt':'old'}}
        after={'amount':'101','new':'2','provenance':{'executedAt':'new'}}
        changes=refresh.differences(refresh.semantic(before),refresh.semantic(after))
        self.assertEqual({x['path'] for x in changes},{'/amount','/new'})
        self.assertEqual(changes[0]['before'],'100')

    def test_missing_public_fixture_stops_regeneration(self):
        instance=refresh.Refresh()
        with self.assertRaisesRegex(ValueError,'tracked public fixture'):
            instance.fixture('0'*64)

    def test_unknown_historical_report_cannot_be_copied_as_new_evidence(self):
        instance=object.__new__(refresh.Refresh)
        with self.assertRaisesRegex(ValueError,'No public regeneration recipe'):
            instance.report({'provenance':{'engine':'PP'},'value':'100'},'unknown')

    def test_refresh_cannot_replace_a_baseline_changed_after_generation(self):
        spec=importlib.util.spec_from_file_location('apply_refresh',ROOT/'tools/oracle/apply-refresh.py')
        apply=importlib.util.module_from_spec(spec); spec.loader.exec_module(apply)
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary).resolve()/'repo'; case=root/'src/reference/cases/test/example';case.mkdir(parents=True)
            name=f'example.pp-{upstream.VERSION}.json'; old=case/name;old.write_text('{"amount":"100"}')
            source=str(old.relative_to(root));digest=hashlib.sha256(old.read_bytes()).hexdigest()
            artifact=Path(temporary)/'artifact'; target=artifact/source;target.parent.mkdir(parents=True);target.write_text('{"amount":"101"}')
            (artifact/'upstream.json').write_text(json.dumps(upstream.PIN))
            (artifact/'diff.json').write_text(json.dumps({'complete':True,'pin':upstream.PIN,'results':[
                {'source':source,'destination':source,'sourceSha256':digest,'sha256':hashlib.sha256(target.read_bytes()).hexdigest()}]}))
            old.write_text('{"amount":"102"}')
            with patch.object(upstream,'ROOT',root), patch('sys.argv',['apply',str(artifact),'--dry-run']):
                with self.assertRaisesRegex(ValueError,'changed since'):
                    apply.main()
