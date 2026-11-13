# Shared Swift targets

Mac and iPhone both use these targets. Shared code must not depend on either app.

| Directory | Responsibility |
| --- | --- |
| [Portfolio/PortfolioCore](Portfolio/PortfolioCore/README.md) | Financial models, rules and calculations. |
| [Portfolio/PortfolioIO](Portfolio/PortfolioIO/README.md) | XML, CSV, IB Flex and statement import. |
| [Portfolio/PortfolioPersistence](Portfolio/PortfolioPersistence/README.md) | SQLite storage, validation and undo. |
| [Portfolio/PortfolioMarketData](Portfolio/PortfolioMarketData/README.md) | Market data providers, search and authentication. |
| [Portfolio/CSQLite](Portfolio/CSQLite/README.md) | System SQLite module map. |
| [Importers/](Importers/PDF/AGENTS.md) | Shared import context and bank-specific PDF adapters. |
| [App/](App/AppContracts/AGENTS.md) | Document contracts and session, workflow state, presentation models, localization and charts. |

See the [architecture guide](../../docs/contributing/architecture.md#dependency-boundaries) for target ownership.
