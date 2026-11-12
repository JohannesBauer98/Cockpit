import PortfolioCore

// Preserve the storage module's existing source interface while pure commands live in Core.
public typealias LedgerCommands = PortfolioCore.LedgerCommands
public typealias LedgerError = PortfolioCore.LedgerError
