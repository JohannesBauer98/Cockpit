# Desktop component instructions

Own domain-specific Mac editors and controls reused by independent features.
Depend on DesignSystem and shared modules; never import Feature targets or CockpitApp.
Sources under PortfolioControls belong to DesktopPortfolioControls. Keep that
target independent of AppInterface and DesktopComponents. Keep compatibility
initializers outside PortfolioControls.
Move workflow rules to shared state and keep platform dialogs here. Follow the root execution policy.
