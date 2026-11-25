import AppContracts
import AppPresentation
import AppSession
import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI
import UniformTypeIdentifiers

enum PhoneImportKind: String, CaseIterable, Identifiable, Sendable {
  case backup, xml, pdf, csv, tradeRepublic, xtb, positions, securities, quotes, flex
  var id: Self { self }
  var title: String {
    switch self {
    case .backup: L10n.text("Open a backup")
    case .xml: L10n.text("Import PP XML")
    case .pdf: L10n.text("PDF statements")
    case .csv: L10n.text("CSV transactions")
    case .tradeRepublic: L10n.legacyText("Trade Republic (CSV)")
    case .xtb: L10n.legacyText("XTB Cash Operations (CSV)")
    case .positions: L10n.text("CSV holdings")
    case .securities: L10n.text("CSV securities")
    case .quotes: L10n.text("CSV quotes")
    case .flex: L10n.text("Interactive Brokers Flex")
    }
  }
  var type: UTType {
    switch self {
    case .backup: UTType(filenameExtension: "sqlite") ?? .data
    case .xml, .flex: .xml
    case .csv, .tradeRepublic, .xtb, .positions, .securities, .quotes: .commaSeparatedText
    case .pdf: .pdf
    }
  }
  var usesDestinations: Bool { [.pdf, .csv, .tradeRepublic, .xtb, .flex, .positions].contains(self) }
  var allowsMapping: Bool { [.csv, .positions, .securities, .quotes].contains(self) }
  var types: [UTType] { type == .commaSeparatedText ? [.commaSeparatedText, .tabSeparatedText] : [type] }
  var symbol: String {
    switch self {
    case .backup: "externaldrive"
    case .xml: "doc.badge.arrow.up"
    case .pdf: "doc.richtext"
    case .csv, .tradeRepublic, .xtb: "tablecells"
    case .positions: "briefcase"
    case .securities: "list.bullet.rectangle"
    case .quotes: "chart.line.uptrend.xyaxis"
    case .flex: "doc.text.magnifyingglass"
    }
  }
}

struct PhoneImportReview: Identifiable, Sendable {
  let id = UUID()
  let expected: DocumentStamp
  let filename: String
  let source: Source

  enum Source: Sendable {
    case batch(ImportBatchPreview)
    case single(ImportPreview)
    case positions(PositionCSVPreview)
    case securities(SecurityCSVPreview)
    case quotes(String, PriceCSVPreview)
  }

  var fileIDs: Set<String> {
    if case .batch(let batch) = source { Set(batch.files.map(\.id)) } else { [] }
  }

  func assemble(_ files: Set<String>) -> ImportPreview {
    switch source {
    case .batch(let batch): assembleImportBatch(batch, including: files).preview
    case .single(let preview): preview
    case .positions(let positions):
      ImportPreview(positions: positions)
    case .securities, .quotes: ImportPreview(source: "CSV")
    }
  }

  static func load(_ urls: [URL], kind: PhoneImportKind, options: PhoneImportOptions,
                   stamp: DocumentStamp, document: PortfolioDocument) throws -> Self {
    guard let first = urls.first else { throw CancellationError() }
    let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
    defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }
    let context = try options.context(for: kind, in: document)
    let source: Source
    switch kind {
    case .pdf:
      source = .batch(try PDFImportLoader.load(urls, context: context))
    case .tradeRepublic:
      source = .single(parseTradeRepublicCSV(try readBytes(from: first), filename: first.lastPathComponent, context: context))
    case .xtb:
      source = .single(parseXTBCSV(try readBytes(from: first), filename: first.lastPathComponent, context: context))
    case .csv:
      source = .single(try parseCSV(readText(from: first), context: context, mapping: options.csvMapping(in: document)))
    case .positions:
      guard let account = document.accounts.first(where: { $0.id == context.accountId }),
        let portfolio = document.portfolios.first(where: { $0.id == context.portfolioId }) else {
        throw ViewInputError(L10n.text("Choose a destination account and portfolio."))
      }
      source = .positions(try parsePositionCSV(readText(from: first), document: document, account: account,
        portfolio: portfolio, mapping: .init(columns: options.fields, delimiter: options.delimiter.first,
          decimalSeparator: options.decimal.first)))
    case .securities:
      source = .securities(try parseSecurityCSV(readText(from: first), document: document,
        mapping: .init(columns: options.fields, delimiter: options.delimiter.first, decimalSeparator: options.decimal.first)))
    case .quotes:
      guard document.securities.contains(where: { $0.id == options.security }) else {
        throw ViewInputError(L10n.text("The security is missing."))
      }
      source = .quotes(options.security, try parsePriceCSV(readText(from: first), mapping: .init(
        dateColumn: options.fields["date"] ?? "Datum", closeColumn: options.fields["quote"] ?? "Kurs",
        delimiter: options.delimiter.first, decimalSeparator: options.decimal.first)))
    case .backup, .xml, .flex:
      throw ViewInputError(L10n.text("This file does not contain a transaction preview."))
    }
    return Self(expected: stamp, filename: first.lastPathComponent, source: source)
  }

  static func readText(from url: URL) throws -> String {
    guard let text = String(data: try readBytes(from: url), encoding: .utf8) else {
      throw ViewInputError(L10n.text("Choose a UTF-8 file."))
    }
    return text
  }

  private static func readBytes(from url: URL) throws -> Data {
    let limit = 32 * 1_024 * 1_024
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    var data = Data()
    while let chunk = try file.read(upToCount: min(limit + 1 - data.count, 256 * 1_024)),
          !chunk.isEmpty {
      try Task.checkCancellation()
      data.append(chunk)
      guard data.count <= limit else { throw ViewInputError(L10n.text("The file is too large.")) }
    }
    return data
  }

}

private extension ImportPreview {
  init(positions: PositionCSVPreview) {
    self.init(source: "CSV")
    securities = positions.securities
    transactions = positions.transactions
    warnings = positions.warnings
    errors = positions.errors
  }
}

struct PhoneExport: FileDocument {
  static var readableContentTypes: [UTType] {
    [.xml, .commaSeparatedText, PhoneImportKind.backup.type]
  }
  let data: Data
  init(_ data: Data) { self.data = data }
  init(configuration: ReadConfiguration) throws {
    guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
    self.data = data
  }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }
}

struct PhoneImportReviewPage: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.hidesFinancialValues) private var hidden
  let review: PhoneImportReview
  let close: () -> Void
  @State private var committing = false
  @State private var selected: Set<String>
  @State private var includedDuplicates: Set<String> = []
  @State private var overwriteQuotes = false

  init(review: PhoneImportReview, close: @escaping () -> Void) {
    self.review = review
    self.close = close
    _selected = State(initialValue: review.fileIDs)
  }

  var body: some View {
    switch review.source {
    case .securities(let preview): securityPreview(preview)
    case .quotes(let id, let preview): quotesPreview(preview, id: id)
    default: transactionPreview
    }
  }

  private var transactionPreview: some View {
    let result = review.assemble(selected)
    let duplicates: Set<String>
    if case .positions(let preview) = review.source {
      duplicates = Set(preview.possibleDuplicatePurchaseIds)
    } else {
      duplicates = model.imports.duplicateImportIds(result)
    }
    let include = includedDuplicates.intersection(duplicates)
    let ready: [PortfolioCore.Transaction]
    if case .positions(let preview) = review.source {
      ready = preview.selection(includingDuplicates: include).transactions
    } else {
      ready = result.transactions.filter { !duplicates.contains($0.id) || include.contains($0.id) }
    }
    let available = ready.count
    return PhoneTaskLayout {
      PhoneMetricPair(
        first: PhoneMetric(title: L10n.text("Ready to import"), value: String(available), sensitive: false),
        second: PhoneMetric(title: L10n.text("Duplicates"), value: String(duplicates.count), sensitive: false))
      if case .batch(let batch) = review.source {
        PhoneSection(L10n.text("Selected files")) {
          let failed = Set(batch.files.filter { !$0.preview.errors.isEmpty }.map(\.id))
          if !selected.isDisjoint(with: failed) {
            PhoneAction(title: L10n.text("Deselect files with errors"), symbol: "minus.circle", prominent: false) {
              selected.subtract(failed)
              includedDuplicates.removeAll()
            }
          }
          PhoneCard {
            ForEach(batch.files, id: \.id) { file in
              Toggle(isOn: Binding(get: { selected.contains(file.id) }, set: { include in
                if include { selected.insert(file.id) } else { selected.remove(file.id) }
                includedDuplicates.removeAll()
              })) {
                VStack(alignment: .leading) {
                  Text(file.filename).font(.subheadline)
                  if !file.preview.errors.isEmpty {
                    Text(L10n.text("Review required")).font(.caption).foregroundStyle(.red)
                  } else {
                    let count = file.preview.transactions.count
                    Text(count == 1 ? L10n.text("1 transaction to import") : L10n.text("%@ transactions to import", String(count)))
                      .font(.caption).foregroundStyle(.secondary)
                  }
                }
              }.padding(12)
            }
          }
        }
      }
      if !result.errors.isEmpty {
        PhoneMessages(title: L10n.text("Import errors"), messages: result.errors, symbol: "exclamationmark.octagon")
      }
      if !result.warnings.isEmpty {
        PhoneMessages(title: L10n.text("Warnings"), messages: result.warnings, symbol: "exclamationmark.triangle")
      }
      if let skipped = result.skippedItems, !skipped.isEmpty {
        PhoneMessages(title: L10n.text("Skipped entries"),
          messages: skipped.map(\.reason), symbol: "arrow.uturn.right")
      }
      if model.stamp != review.expected {
        PhoneMessages(title: L10n.text("Review required"),
          messages: [L10n.text("The portfolio has changed since the preview. Create a new preview.")],
          symbol: "exclamationmark.triangle")
      }
      PhoneSection(L10n.text("Transactions")) {
        if result.transactions.isEmpty {
          PhoneEmpty(title: L10n.text("No transactions to preview"), symbol: "tray")
        } else {
          PhoneCard {
            ForEach(result.transactions) { transaction in
              let security = model.security(transaction.securityId)
                ?? result.securities.first { $0.id == transaction.securityId }
              PhoneRow(title: security?.name ?? bookingLabel(transaction.type),
                detail: [model.owner(transaction), WorkbenchFormat.dayLabel(transaction.date)]
                  .joined(separator: " · "),
                symbol: duplicates.contains(transaction.id) ? "doc.on.doc" : "checkmark.circle",
                value: WorkbenchFormat.money(transaction.amount, transaction.currency))
              if !hidden {
                bookingDetails(transaction)
              }
              if duplicates.contains(transaction.id) {
                Toggle(L10n.text("Include duplicate"), isOn: Binding(get: { includedDuplicates.contains(transaction.id) }, set: {
                  let ids = result.linkedBookingIds(including: [transaction.id])
                  if $0 { includedDuplicates.formUnion(ids) } else { includedDuplicates.subtract(ids) }
                })).padding(.horizontal, 13).padding(.bottom, 8).disabled(hidden)
              }
              Divider().padding(.leading, 14)
            }
          }
        }
      }
      destinationSummary(ready)
    } footer: {
      PhoneAction(title: available == 1 ? L10n.text("Import 1 transaction") : L10n.text("Import %@ transactions", String(available)),
        symbol: "tray.and.arrow.down") {
        commit {
          if case .positions(let preview) = review.source {
            return await model.imports.commitPositionCSVInBackground(preview, includingDuplicates: include,
              expected: review.expected)
          }
          return await model.imports.commitImportInBackground(result, includingDuplicates: include, expected: review.expected)
        }
      }.accessibilityIdentifier("phone.import.commit")
        .disabled(committing || hidden || available == 0 || !result.errors.isEmpty || model.stamp != review.expected)
    }
  }

  @ViewBuilder private func destinationSummary(_ transactions: [PortfolioCore.Transaction]) -> some View {
    let targets = Set(transactions.map {
      $0.ownerType == "portfolio" ? LedgerDetailTarget.portfolio($0.ownerId) : .account($0.ownerId)
    })
    let document = model.document
    let accounts = document.accounts.filter { targets.contains(.account($0.id)) }
    let portfolios = document.portfolios.filter { targets.contains(.portfolio($0.id)) }
    if !accounts.isEmpty || !portfolios.isEmpty {
      PhoneCard {
        ForEach(accounts) {
          PhoneRow(title: $0.name, detail: L10n.text("Destination Account"), symbol: "building.columns")
        }
        ForEach(portfolios) {
          PhoneRow(title: $0.name, detail: L10n.text("Destination Portfolio"), symbol: "briefcase")
        }
      }.accessibilityIdentifier("phone.import.destinations")
    }
  }

  private func bookingDetails(_ booking: PortfolioCore.Transaction) -> some View {
    DisclosureGroup {
      PhoneRow(title: L10n.text("Type"), detail: bookingLabel(booking.type))
      if WorkbenchFormat.decimal(booking.shares) != 0 {
        PhoneRow(title: L10n.text("Shares"), value: WorkbenchFormat.number(booking.shares))
      }
      ForEach(Array(booking.units.enumerated()), id: \.offset) { _, unit in
        let title = switch unit.type {
        case "FEE": L10n.text("Fees")
        case "TAX": L10n.text("Taxes")
        case "GROSS_VALUE": L10n.text("Gross amount")
        default: unit.type
        }
        PhoneRow(title: title, value: WorkbenchFormat.money(unit.amount, unit.currency))
        if let amount = unit.forexAmount, let currency = unit.forexCurrency {
          PhoneRow(title: L10n.text("Gross Amount in Foreign Currency"), value: WorkbenchFormat.money(amount, currency))
        }
        if let rate = unit.exchangeRate {
          PhoneRow(title: L10n.text("Exchange rate"), value: WorkbenchFormat.number(rate))
        }
      }
      if let note = booking.note, !note.isEmpty {
        PhoneRow(title: L10n.text("Note"), detail: note)
      }
    } label: {
      Text(L10n.text("Transaction details")).font(.subheadline)
    }.padding(.horizontal, 13).padding(.bottom, 10)
  }

  @ViewBuilder private func securityPreview(_ preview: SecurityCSVPreview) -> some View {
    PhoneTaskLayout {
      if !preview.errors.isEmpty { PhoneMessages(title: L10n.text("Import errors"), messages: preview.errors, symbol: "exclamationmark.octagon") }
      if !preview.warnings.isEmpty { PhoneMessages(title: L10n.text("Warnings"), messages: preview.warnings, symbol: "exclamationmark.triangle") }
      PhoneCard {
        ForEach(preview.created) { row in
          PhoneRow(title: row.name, detail: row.isin ?? row.currency, symbol: "plus.circle")
        }
        ForEach(preview.updates.map(\.after)) { row in
          PhoneRow(title: row.name, detail: row.isin ?? row.currency, symbol: "pencil.circle")
        }
      }
    } footer: {
      PhoneAction(title: L10n.text("Import securities"), symbol: "tray.and.arrow.down") {
        commit { await model.imports.commitSecurityCSVInBackground(preview, expected: review.expected) }
      }.disabled(committing || hidden || model.stamp != review.expected || !preview.errors.isEmpty
        || (preview.created.isEmpty && preview.updates.isEmpty))
    }
  }

  @ViewBuilder private func quotesPreview(_ preview: PriceCSVPreview, id: String) -> some View {
    if let security = model.security(id) {
      let existing = Dictionary(security.prices.map { ($0.date, $0) }, uniquingKeysWith: { _, newest in newest })
      let candidates = preview.prices.filter {
        existing[$0.date] == nil || (overwriteQuotes && existing[$0.date] != $0)
      }
      PhoneTaskLayout {
        if !preview.errors.isEmpty { PhoneMessages(title: L10n.text("Import errors"), messages: preview.errors, symbol: "exclamationmark.octagon") }
        if !preview.warnings.isEmpty { PhoneMessages(title: L10n.text("Warnings"), messages: preview.warnings, symbol: "exclamationmark.triangle") }
        PhoneCard {
          PhoneRow(title: security.name, symbol: "chart.line.uptrend.xyaxis")
          Toggle(L10n.text("Replace existing quotes that differ"), isOn: $overwriteQuotes).phoneControlRow()
          ForEach(preview.prices, id: \.date) { price in
            PhoneRow(title: WorkbenchFormat.dayLabel(price.date), value: WorkbenchFormat.quote(price.value, security.currency))
          }
        }
      } footer: {
        PhoneAction(title: L10n.text("Import quotes"), symbol: "tray.and.arrow.down") {
          commit {
            guard !hidden, model.session.requireCurrentDocument(review.expected) else { return false }
            return await model.session.updateDocumentInBackground("Quotes imported") { document in
              guard let index = document.securities.firstIndex(where: { $0.id == id }) else {
                throw ViewInputError(L10n.text("The security is missing."))
              }
              applyPriceCSV(candidates, to: &document.securities[index])
            }
          }
        }.disabled(committing || hidden || candidates.isEmpty || model.stamp != review.expected || !preview.errors.isEmpty)
      }
    }
  }

  private func commit(_ action: @escaping @MainActor () async -> Bool) {
    guard !committing else { return }
    committing = true
    Task {
      defer { committing = false }
      if await action() { close() }
    }
  }
}

struct PhoneMessages: View {
  let title: String
  let messages: [String]
  let symbol: String
  var body: some View {
    PhoneSection(title) {
      PhoneCard {
        FinancialContent(minHeight: 48) {
          ForEach(Array(messages.enumerated()), id: \.offset) { _, text in
            PhoneRow(title: L10n.legacyText(text), symbol: symbol)
          }
        }
      }
    }
  }
}
