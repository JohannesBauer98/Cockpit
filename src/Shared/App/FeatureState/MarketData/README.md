# MarketDataState

MarketDataCoordinator owns quote, dividend and exchange-rate request lifecycles
against DocumentEditing. Both apps inject their session, download implementations
and activity persistence. The service handles cancellation and rejects stale
quote results and stale validated dividend candidates.

The desktop and phone policies retain existing warning and exchange-rate revision
behavior. Discovery, source configuration, batch merging and freshness helpers stay
in this target. Credential transport and storage belong to PortfolioMarketData;
dialogs and navigation belong to the platform shells.
