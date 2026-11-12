# Native checks

`PortfolioChecks` is an executable Swift check suite that runs with the macOS Command Line Tools. The entry point in `main.swift` selects the check group and reports totals.

| Directory | `PP_CHECK_MODULES` value |
| --- | --- |
| [Core](Core/README.md) | `core` |
| [IO](IO/README.md) | `io` |
| [Persistence](Persistence/README.md) | `persistence` |
| [MarketData](MarketData/README.md) | `market` |
| Authentication | `authentication` |
| Private | `private` |
| Support | Shared fixture loading |

Run `python3 tools/check-native.py` from the repository root. To run selected groups, set a comma-separated value such as `PP_CHECK_MODULES=io,persistence`.
