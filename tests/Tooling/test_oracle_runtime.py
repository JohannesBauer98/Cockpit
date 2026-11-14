"""Offline contracts for oracle compilation and provenance; never launch Java."""
import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from tools.oracle import runtime


class OracleRuntimeTests(unittest.TestCase):
    def test_compile_checks_pins_and_preserves_source_order_and_options(self):
        with TemporaryDirectory() as temporary:
            root = Path(temporary)
            core = root / 'core.jar'
            compiler = root / 'compiler.jar'
            pin = {'jars': {'name.abuchen.portfolio': {'file': core.name, 'sha256': 'core-hash'}}}
            cp = os.pathsep.join([str(root / 'stubs'), str(core)])
            with patch.multiple(runtime.upstream, PLUGINS=root, COMPILER=compiler,
                                COMPILER_SHA='compiler-hash', PIN=pin), \
                    patch.object(runtime.upstream, 'verify') as verify, \
                    patch.object(runtime.subprocess, 'run') as run:
                runtime.compile_harness(['Second.java', 'First.java'], root / 'classes',
                                        classpath=cp, capture_output=True, text=True)
            self.assertEqual(verify.call_args_list[0].args, (compiler, 'compiler-hash'))
            self.assertEqual(verify.call_args_list[1].args, (core, 'core-hash'))
            command = run.call_args.args[0]
            self.assertEqual(command[-2:], ['Second.java', 'First.java'])
            self.assertEqual(command[command.index('-cp') + 1], cp)
            self.assertEqual(run.call_args.kwargs, {'capture_output': True, 'text': True})

    def test_missing_core_or_failed_checksum_never_compiles(self):
        with TemporaryDirectory() as temporary:
            root = Path(temporary)
            core = root / 'core.jar'
            pin = {'jars': {'name.abuchen.portfolio': {'file': core.name, 'sha256': 'hash'}}}
            with patch.multiple(runtime.upstream, PLUGINS=root, PIN=pin), \
                    patch.object(runtime.upstream, 'verify') as verify, \
                    patch.object(runtime.subprocess, 'run') as run:
                with self.assertRaises(ValueError):
                    runtime.compile_harness(['Oracle.java'], root / 'classes',
                                            classpath=str(root / 'other.jar'))
                verify.side_effect = ValueError('checksum mismatch')
                with self.assertRaises(ValueError):
                    runtime.compile_harness(['Oracle.java'], root / 'classes', classpath=str(core))
                run.assert_not_called()

    def test_runtime_provenance_does_not_mutate_historical_result(self):
        original = {'cases': [], 'provenance': {'executedAt': 'historical', 'sourceSha256': 'source'}}
        with patch.object(runtime, 'sha256', return_value='runtime-hash'):
            value = json.loads(runtime.dumps(original))
        self.assertEqual(value['provenance']['runtimeSha256'], 'runtime-hash')
        self.assertEqual(value['provenance']['executedAt'], 'historical')
        self.assertEqual(original, {'cases': [], 'provenance': {'executedAt': 'historical', 'sourceSha256': 'source'}})

    def test_candidate_core_requires_its_explicit_checksum(self):
        with TemporaryDirectory() as temporary:
            root = Path(temporary)
            candidate = root / 'candidate.jar'
            with patch.object(runtime.upstream, 'verify') as verify, \
                    patch.object(runtime.subprocess, 'run') as run:
                runtime.compile_harness(['Oracle.java'], root / 'classes',
                                        classpath=str(candidate),
                                        core_override=(candidate, 'candidate-hash'), check=True)
            self.assertIn((candidate, 'candidate-hash'), [call.args for call in verify.call_args_list])
            run.assert_called_once()
