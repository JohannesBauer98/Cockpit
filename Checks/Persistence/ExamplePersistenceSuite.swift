struct ExamplePersistenceCheckSuite: CheckSuite {
  static let module: CheckModule = .persistence
  static let name = "persistence.example"
  static func run() async throws -> Int { try ExamplePortfolioFixture.load().checkPersistence() }
}
