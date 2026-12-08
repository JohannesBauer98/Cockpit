import Foundation

do {
  let serialSuites = CoreSuites.all + IOSuites.serial + PersistenceSuites.all
    + MarketDataSuites.all + AuthenticationSuites.all + PrivateSuites.all
  let suites = serialSuites + IOSuites.pdfAdapters
  let environment = ProcessInfo.processInfo.environment
  if let selection = environment["PP_CHECK_MODULES"] { print("Selected check modules: " + selection) }
  if let selection = environment["PP_CHECK_SUITES"] { print("Selected check suites: " + selection) }
  let modules = try checkSelection(
    environment["PP_CHECK_MODULES"], valid: Set(CheckModule.allCases.map(\.rawValue)), label: "check modules")
  let names = try checkSelection(
    environment["PP_CHECK_SUITES"], valid: Set(suites.map { $0.name }), label: "check suites")
  func isSelected(_ suite: any CheckSuite.Type) -> Bool {
    modules.contains(suite.module.rawValue) && names.contains(suite.name)
  }
  let serial = serialSuites.filter(isSelected)
  let adapters = IOSuites.pdfAdapters.filter(isSelected)
  guard !serial.isEmpty || !adapters.isEmpty else { throw CheckFailure(description: "No check suites selected") }
  var counts: [CheckModule: Int] = [:]
  for suite in serial {
    let result = try await suite.run()
    counts[suite.module, default: 0] += result
  }
  let adapterChecks = try await concurrentCheckCount(adapters) { suite in try await suite.run() }
  counts[.io, default: 0] += adapterChecks
  let core = counts[.core, default: 0], io = counts[.io, default: 0]
  let persistence = counts[.persistence, default: 0], market = counts[.market, default: 0]
  let authentication = counts[.authentication, default: 0], privateChecks = counts[.private, default: 0]
  print(
    "Native checks passed: \(core + io + persistence + privateChecks + market + authentication) (Core \(core), IO \(io), Persistence \(persistence), Market data \(market), Authentication \(authentication), Private reference \(privateChecks))")
} catch {
  FileHandle.standardError.write(Data("Check failed: \(error)\n".utf8))
  exit(1)
}
