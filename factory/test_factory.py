"""Geschäftsregeln der Factory: keine Erledigung ohne Abhängigkeiten/Nachweis."""
from copy import deepcopy
from pathlib import Path
import importlib.util
import json
import unittest

spec = importlib.util.spec_from_file_location('factory_cli', Path(__file__).resolve().parents[1] / 'tools/factory.py')
factory = importlib.util.module_from_spec(spec)
spec.loader.exec_module(factory)


class FactoryEvidenceChecks(unittest.TestCase):
    def setUp(self):
        self.matrix, self.tasks = deepcopy(factory.load())

    def test_current_inventory_and_native_evidence(self):
        self.assertEqual(factory.validate(self.matrix, self.tasks), [])
        verified = [f for f in self.matrix['features'] if f['status'] == 'verified']
        self.assertTrue(verified)
        for feature in verified:
            for path in feature['evidence']:
                evidence = json.loads((factory.ROOT / path).read_text())
                self.assertIn('Native Swift', evidence.get('implementation', ''))

    def test_false_full_parity_rejected(self):
        self.matrix['fullParity'] = True
        self.assertTrue(any('Produktparität' in e for e in factory.validate(self.matrix, self.tasks)))

    def test_missing_verification_evidence_rejected(self):
        feature = next(f for f in self.matrix['features'] if f['status'] == 'verified')
        feature['evidence'] = []
        self.assertTrue(any('Referenznachweis fehlt' in e for e in factory.validate(self.matrix, self.tasks)))

    def test_cycle_rejected(self):
        self.tasks[0]['dependsOn'] = [self.tasks[0]['id']]
        self.assertTrue(any('Abhängigkeitszyklus' in e for e in factory.validate(self.matrix, self.tasks)))

    def test_unknown_dependency_rejected(self):
        self.tasks[0]['dependsOn'] = ['nonexistent']
        self.assertTrue(any('Unbekannte Abhängigkeit' in e for e in factory.validate(self.matrix, self.tasks)))

    def test_unfinished_dependency_blocks_completion(self):
        self.tasks[0]['status'] = 'done'
        self.tasks[0]['dependsOn'] = [self.tasks[1]['id']]
        self.tasks[1]['status'] = 'active'
        self.tasks[1]['dependsOn'] = []
        self.assertTrue(any('hängt von offener Aufgabe ab' in e for e in factory.validate(self.matrix, self.tasks)))


    def test_done_task_requires_evidence(self):
        self.tasks[0]['evidence'] = []
        self.assertTrue(any('Erledigungsnachweis fehlt' in e for e in factory.validate(self.matrix, self.tasks)))

    def test_done_task_rejects_missing_evidence_file(self):
        self.tasks[0]['evidence'] = ['reference/nonexistent.json']
        self.assertTrue(any('Erledigungsnachweis oracle-baseline' in e for e in factory.validate(self.matrix, self.tasks)))

    def test_done_task_rejects_source_file_as_evidence(self):
        self.tasks[0]['evidence'] = ['native/Checks/IOChecks.swift']
        self.assertTrue(any('öffentlichen Referenzverzeichnis' in e for e in factory.validate(self.matrix, self.tasks)))

    def test_original_values_alone_do_not_complete_native_task(self):
        self.tasks[0]['evidence'] = ['reference/security-events.pp-0.90.0.json']
        self.assertTrue(any('Kein bestandener nativer Vergleich' in e for e in factory.validate(self.matrix, self.tasks)))

    def test_done_task_rejects_failed_comparison(self):
        from unittest.mock import patch
        real = factory.json.loads
        def failed(payload):
            value = real(payload)
            if isinstance(value, dict) and value.get('implementation', '').startswith('Native Swift'):
                value['passed'] = False
            return value
        with patch.object(factory.json, 'loads', side_effect=failed):
            self.assertTrue(any('Erledigungsnachweis oracle-baseline' in e for e in factory.validate(self.matrix, self.tasks)))

    def test_unknown_task_status_rejected(self):
        self.tasks[0]['status'] = 'verified'
        self.assertTrue(any('Ungültiger Aufgabenstatus' in e for e in factory.validate(self.matrix, self.tasks)))

    def test_task_scope_is_required(self):
        self.tasks[0].pop('scope')
        self.assertTrue(any('Aufgabengeltungsbereich fehlt' in e for e in factory.validate(self.matrix, self.tasks)))

    def test_done_task_evidence_cannot_escape_reference_directory(self):
        self.tasks[0]['evidence'] = ['reference/../../outside.json']
        self.assertTrue(any('öffentlichen Referenzverzeichnis' in e for e in factory.validate(self.matrix, self.tasks)))


if __name__ == '__main__':
    unittest.main()
