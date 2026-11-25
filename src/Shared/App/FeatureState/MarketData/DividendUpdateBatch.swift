import AppContracts
import Foundation
import PortfolioCore
import PortfolioMarketData

@MainActor package struct DividendDownloads {
  package var hasKey: @MainActor () -> Bool = { QuoteAPIKeyStore.contains(.divvyDiary) }
  package var readKey: @MainActor () throws -> String? = { try QuoteAPIKeyStore.read(.divvyDiary) }
  package var events: @MainActor (Security, String) async throws -> [SecurityEvent] = {
    try await downloadDivvyDiaryDividends(for: $0, apiKey: $1)
  }

  package init() {}
}

package struct DividendUpdateBatch: Sendable {
  private let downloads: [(Security, [SecurityEvent])]
  private let warnings: [String]

  @MainActor package static func download(
    _ securities: [Security], key: String, using source: DividendDownloads,
    isCurrent: () -> Bool, didFinish: () -> Void
  ) async throws -> Self {
    var downloads: [(Security, [SecurityEvent])] = []
    var warnings: [String] = []
    for security in securities {
      try Task.checkCancellation()
      guard isCurrent() else { throw CancellationError() }
      do {
        downloads.append((security, try await source.events(security, key)))
      } catch is CancellationError {
        throw CancellationError()
      } catch { warnings.append("\(security.name): \(error.localizedDescription)") }
      try Task.checkCancellation()
      guard isCurrent() else { throw CancellationError() }
      didFinish()
    }
    return Self(downloads: downloads, warnings: warnings)
  }

  package struct Merge: Sendable {
    package let document: PortfolioDocument
    package let accepted: Int
    package let added: Int
    package let removed: Int
    package let warnings: [String]

    package var status: String {
      L10n.text("Dividend events updated for %@ securities (%@ added, %@ removed)",
        String(accepted), String(added), String(removed))
    }
  }

  package func merged(into document: PortfolioDocument) -> Merge {
    var updated = document
    var warnings = warnings
    var accepted = 0
    var added = 0
    var removed = 0
    for (snapshot, events) in downloads {
      do {
        guard let index = updated.securities.firstIndex(where: { $0.id == snapshot.id }) else {
          throw MarketDataError.invalid(L10n.text("The security has been removed."))
        }
        let result = try mergeDownloadedDividendEvents(
          events, snapshot: snapshot, into: &updated.securities[index])
        if result.changed {
          accepted += 1
          added += result.added
          removed += result.removed
        }
      } catch { warnings.append("\(snapshot.name): \(error.localizedDescription)") }
    }
    return Merge(document: updated, accepted: accepted, added: added, removed: removed, warnings: warnings)
  }
}
