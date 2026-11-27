import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import SwiftUI

/// Backup and the ordinary revision-checked save are mandatory for every repair.
@MainActor @discardableResult package func commitIndexCurrencyRepair(
  _ candidate: PortfolioDocument, expected: DocumentStamp, in model: FeatureModel,
  writeBackup: (DatabaseBackupRequest) async throws -> Void
) async -> Bool {
  guard model.databaseReady, DocumentStamp(model) == expected else {
    model.error = L10n.text("The portfolio changed. Close the correction and create a new preview.")
    return false
  }
  do {
    guard let backup = model.prepareBackup?() else {
      throw ViewInputError(L10n.text("The database backup could not be created. No changes were saved."))
    }
    try await Task.detached(priority: .userInitiated) { try validatePortfolioXMLMutation(candidate) }.value
    try await writeBackup(backup)
    try Task.checkCancellation()
    guard DocumentStamp(model) == expected else {
      throw ViewInputError(L10n.text("The portfolio changed. Close the correction and create a new preview."))
    }
    return await model.saveDocumentInBackground(candidate,
      description: L10n.text("Index quote currency corrected to USD"),
      statusMessage: L10n.text("Index quote currency corrected to USD"), expected: expected)
  } catch {
    model.error = error.localizedDescription
    return false
  }
}

package struct IndexCurrencyRepairSheet: View {
  @ObservedObject private var model: FeatureModel
  private let original: PortfolioDocument
  private let stamp: DocumentStamp
  private let onSaved: () -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var selected: String
  @State private var treatment = IndexQuoteTreatment.reload
  @State private var candidate: PortfolioDocument?
  @State private var loading = false
  @State private var saving = false
  @State private var error: String?
  @State private var task: Task<Void, Never>?

  package init(model: FeatureModel, securityId: String? = nil, onSaved: @escaping () -> Void = {}) {
    self.model = model
    original = model.document
    stamp = DocumentStamp(model)
    self.onSaved = onSaved
    _selected = State(initialValue: securityId ?? model.document.securities.first {
      canRepairYahooIndexCurrency($0, in: model.document)
    }?.id ?? "")
  }

  private var security: Security? { original.securities.first { $0.id == selected } }
  private var replacement: Security? { candidate?.securities.first { $0.id == selected } }

  package var body: some View {
    SheetLayout(title: L10n.text("Correct index currency"), error: error,
      actionTitle: candidate == nil ? L10n.text("Create preview") : L10n.text("Apply correction"),
      cancel: { task?.cancel(); dismiss() },
      submit: { if candidate == nil { prepare() } else { save() } }, submitting: loading) {
      Picker(L10n.text("Index"), selection: $selected) {
        ForEach(original.securities.filter { canRepairYahooIndexCurrency($0, in: original) }) {
          Text($0.name + " · " + ($0.ticker ?? "")).tag($0.id)
        }
      }
      Text(L10n.text("Yahoo supplies these indices in USD. EUR reports use the exchange rate for each valuation date."))
        .font(.caption).foregroundStyle(.secondary)
      Picker(L10n.text("Existing quote values"), selection: $treatment) {
        Text(L10n.text("Reload original USD quotes")).tag(IndexQuoteTreatment.reload)
        Text(L10n.text("Values are already USD")).tag(IndexQuoteTreatment.alreadyUSD)
        Text(L10n.text("Convert from the configured currency")).tag(IndexQuoteTreatment.convert)
      }
      .pickerStyle(.radioGroup)
      Text(L10n.text("Choose the actual currency of the existing values. Reload the series if their currency is uncertain or mixed."))
        .font(.caption).foregroundStyle(.secondary)
      if let security {
        LabeledContent(L10n.text("Quote currency"), value: security.currency + " → USD")
        LabeledContent(L10n.text("Existing historical quotes"), value: String(security.prices.count))
      }
      if let replacement {
        Section(L10n.text("Correction preview")) {
          LabeledContent(L10n.text("Historical quotes after correction"), value: String(replacement.prices.count))
          if let first = replacement.prices.first, let last = replacement.prices.last {
            LabeledContent(L10n.text("History coverage"), value: first.date + " – " + last.date)
          }
          if let old = security?.prices.first,
            let new = replacement.prices.first(where: { $0.date == old.date }) {
            LabeledContent(old.date) {
              FinancialValue(old.value + " " + (security?.currency ?? "") + " → " + new.value + " USD")
            }
          }
          if let latest = replacement.latest {
            LabeledContent(L10n.text("Latest quote")) {
              FinancialValue(latest.value + " USD · " + latest.date)
            }
          }
          Text(L10n.text("A database backup is saved next to the portfolio before applying. You can also undo the correction."))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
    .interactiveDismissDisabled(saving)
    .accessibilityIdentifier("index-currency-repair")
    .onChange(of: selected) { _, _ in candidate = nil; error = nil }
    .onChange(of: treatment) { _, _ in candidate = nil; error = nil }
    .onDisappear { task?.cancel() }
  }

  private func prepare() {
    guard let security else { return }
    loading = true
    error = nil
    task = Task { @MainActor in
      defer { loading = false }
      do {
        var history: QuoteResult?
        var latest: LatestQuote?
        if treatment == .reload {
          var source = security
          source.currency = "USD"
          history = try await downloadQuotes(for: source,
            from: security.prices.map(\.date).min() ?? "2000-01-01")
          try Task.checkCancellation()
          latest = try await downloadLatestQuote(for: source)
        }
        try Task.checkCancellation()
        guard stamp == DocumentStamp(model) else {
          throw ViewInputError(L10n.text("The portfolio changed. Close the correction and create a new preview."))
        }
        candidate = try repairingYahooIndexCurrency(in: original, securityId: selected,
          treatment: treatment, history: history, latest: latest, asOf: ReportDate.day(Date()))
      } catch is CancellationError {
        return
      } catch {
        self.error = L10n.text(error.localizedDescription)
      }
    }
  }

  private func save() {
    guard !loading, let candidate else { return }
    loading = true
    saving = true
    error = nil
    task = Task {
      defer { saving = false; loading = false }
      let saved = await commitIndexCurrencyRepair(candidate, expected: stamp, in: model) { backup in
        guard let database = model.activeDatabaseURL else {
          throw ViewInputError(L10n.text("The database is unavailable."))
        }
        let directory = database.deletingLastPathComponent().appendingPathComponent("Backups")
        try await Task.detached(priority: .utility) {
          try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }.value
        try await backup.writeInBackground(to: directory.appendingPathComponent("IndexCurrency-" + UUID().uuidString + ".sqlite"))
      }
      guard stamp.identity == model.documentIdentity else { return }
      if saved {
        dismiss()
        onSaved()
        // Recheck both affected indices so the second conflict remains visible
        // after repairing the first one. Crypto sources are outside this action.
        model.updateQuotes(securityIds: Set(original.securities.filter {
          canRepairYahooIndexCurrency($0, in: original)
        }.map(\.id)))
        if original.baseCurrency != "USD" { model.updateExchangeRates() }
      } else {
        error = model.error
        model.error = nil
      }
    }
  }
}
