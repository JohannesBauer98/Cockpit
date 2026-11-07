# Portfolio IO

This Swift module exchanges portfolio and transaction data. It depends on PortfolioCore for domain types and returns previews or documents to its callers.

| Directory | Responsibility |
| --- | --- |
| [XML](XML/README.md) | Portfolio Performance XML and XStream references |
| [CSV](CSV/README.md) | Table imports and broker-specific CSV formats |
| [PDF](PDF/README.md) | Extracted statement text and provider adapters |
| [Flex](Flex/README.md) | Interactive Brokers Flex XML |
| [Import](Import/README.md) | Shared preview, validation, and batch reconciliation |

Run the IO and persistence checks from the repository root with `PP_CHECK_MODULES=io,persistence python3 tools/check-native.py`.

PDF implementation and shared preview types live in the `PDFAdapters` and `ImportKit` targets under `native/Modules/Importers/`. This target re-exports the existing public import interface and owns interchange composition and XML-safe document application.
