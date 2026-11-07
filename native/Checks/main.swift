import Foundation

struct CheckFailure: Error, CustomStringConvertible {
  let description: String
}
func require(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
  guard try condition() else { throw CheckFailure(description: message) }
}

do {
  let requested = ProcessInfo.processInfo.environment["PP_CHECK_MODULES"]
  let modules = Set(
    (requested ?? "core,io,persistence,private,market,authentication").split(separator: ",").map(
      String.init))
  let valid: Set<String> = ["core", "io", "persistence", "private", "market", "authentication"]
  guard !modules.isEmpty, modules.isSubset(of: valid) else {
    throw CheckFailure(
      description:
        "Unknown check module. Allowed modules are core,io,persistence,private,market,authentication")
  }
  if requested != nil {
    print("Selected check modules: " + modules.sorted().joined(separator: ", "))
  }
  let example = modules.contains("io") || modules.contains("persistence")
    ? try ExamplePortfolioFixture.load() : nil
  let core = modules.contains("core")
    ? try runCoreChecks() + runCrossCurrencyChecks() + runPaymentsBoundaryChecks()
      + runMarketDataFreshnessChecks() : 0
  let io = modules.contains("io")
    ? try runImportCheckSuite() + (example?.checkXMLRoundtrip() ?? 0) : 0
  let persistence =
    modules.contains("persistence")
    ? try runPersistenceChecks() + runBatchDeletionChecks() + runExDatePersistenceChecks()
      + (example?.checkPersistence() ?? 0) : 0
  let privateChecks = modules.contains("private") ? try runPrivateCoreChecks() : 0
  let market = modules.contains("market") ? try await runMarketDataCheckSuite() : 0
  let authentication = modules.contains("authentication") ? try await runAuthenticationChecks() : 0
  print(
    "Native checks passed: \(core + io + persistence + privateChecks + market + authentication) (Core \(core), IO \(io), Persistence \(persistence), Market data \(market), Authentication \(authentication), Private reference \(privateChecks))"
  )
} catch {
  FileHandle.standardError.write(Data("Check failed: \(error)\n".utf8))
  exit(1)
}
