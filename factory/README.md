# Feature and task inventory

`features.json` records implementation status and evidence against Portfolio Performance 0.90.0. `tasks.json` records work, prerequisites, acceptance criteria, and completion evidence.

Run these commands from the repository root.

```sh
python3 tools/factory.py check
python3 tools/factory.py status
python3 tools/factory.py next
python3 -m unittest discover -s factory -p 'test_*.py'
```

Read the recorded scope before relying on a status. A verified feature describes its measured cases. A completed task needs passing native evidence and completed dependencies. For verification inputs and commands, see [Verification](../docs/VERIFICATION.md).
