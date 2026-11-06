# PortfolioMarketData

Market-data clients and parsers shared by the app and CLI. They return domain values for the caller to validate and persist.

| Area | Responsibilities |
| --- | --- |
| [Authentication](Authentication/) | PP OAuth, Keychain integration, and provider credential identifiers |
| [Dividends](Dividends/) | Dividend and exchange lookups |
| [ExchangeRates](ExchangeRates/) | Historical FX downloads |
| [Quotes](Quotes/) | Quote routing, current quotes, and history merge rules |
| [Quotes/Formats](Quotes/Formats/) | Configurable JSON and HTML feeds, URL expansion, and page traversal |
| [Quotes/Providers](Quotes/Providers/) | Provider-specific quote clients |
| [Search](Search/) | Security lookup and provider result parsing |
| [Transport](Transport/) | Common HTTP response handling and quote caching |
