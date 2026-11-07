# Factory boundaries

Keep `ownership.json` exhaustive and ordered from specific paths to broad infrastructure rules. An unowned path is an error. Changes to interchange, persistence or shared infrastructure must continue selecting the full gate. Validate with `python3 tools/affected-checks.py --validate` and `python3 -m unittest discover -s tools -p 'test_factory.py'`.

Native and view registries are generated from local suite declarations. New work should own a suite and its fixtures together; do not add dispatch calls to an executable entry point.
