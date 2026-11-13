# PortfolioMarketData agent guide

- Keep provider-specific parsing next to its adapter. Use the common routing, transport, and normalization code for behavior that providers share.
- Preserve upstream formats and provider identifiers. Use the existing response limits, bounded pagination, redirect policies, and redaction rules.
- Keep credentials in their own Keychain services. Omit credentials, request URLs, and private response bodies from diagnostics and test fixtures.
- When explicitly requested, run `PP_CHECK_MODULES=market,authentication python3 tools/check-native.py` from the repository root. Use the existing injected transports and public fixtures for repeatable checks.
