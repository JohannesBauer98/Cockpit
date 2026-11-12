# IO checks

Import checks cover the XML, CSV, Flex, and [PDF](PDF/README.md) format families and shared preview and batch rules. `ImportCheckSuite.swift` registers IO checks. Local and public example round trips use the fixture loader in `../Support`.

Run with `PP_CHECK_MODULES=io python3 tools/check-native.py`.
