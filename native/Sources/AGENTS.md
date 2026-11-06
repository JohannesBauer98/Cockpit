# Source instructions

Start with the owning target's instructions. Put shared financial rules in PortfolioCore and avoid cross-dependencies between the IO, storage, and market data adapters. Compose those targets in the application or CLI. Keep executable entry points small.
