import Foundation

struct CheckFailure: Error, CustomStringConvertible {
  let description: String
}
func require(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
  guard try condition() else { throw CheckFailure(description: message) }
}

do {
  let core = try runCoreChecks()
  let io = try runIOChecks() + runImportBatchChecks()
  let persistence = try runPersistenceChecks()
  let privateChecks = try runPrivateCoreChecks()
  let market =
    try runMarketDataChecks() + runExchangeQuoteChecks() + runAMFIQuoteChecks()
    + (try await runSecuritySearchChecks())
  let authentication = try await runAuthenticationChecks()
  print(
    "Native Prüfungen bestanden: \(core + io + persistence + privateChecks + market + authentication) (Kern \(core), XML \(io), Datenbank \(persistence), Kurse \(market), Anmeldung \(authentication), private Referenz \(privateChecks))"
  )
} catch {
  FileHandle.standardError.write(Data("Prüfung fehlgeschlagen: \(error)\n".utf8))
  exit(1)
}
