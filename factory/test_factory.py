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


if __name__ == '__main__':
    unittest.main()
