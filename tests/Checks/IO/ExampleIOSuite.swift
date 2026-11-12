struct ExampleIOCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.example"
  static func run() async throws -> Int { try ExamplePortfolioFixture.load().checkXMLRoundtrip() }
}
