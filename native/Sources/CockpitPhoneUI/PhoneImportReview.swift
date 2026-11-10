import AppContracts
import AppPresentation
import AppSession
import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI
import UniformTypeIdentifiers

enum PhoneImportKind: String, CaseIterable, Identifiable, Sendable {
  case backup, xml, pdf, csv, positions, securities, quotes, flex
  var id: Self { self }
  var title: String {
    switch self {
    case .backup: L10n.text("Open a backup")
    case .xml: L10n.text("Import PP XML")
    case .pdf: L10n.text("PDF statements")
    case .csv: L10n.text("CSV transactions")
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
    case .csv, .positions, .securities, .quotes: .commaSeparatedText
    case .pdf: .pdf
    }
  }
  var needsAccount: Bool { [.pdf, .csv, .flex, .positions].contains(self) }
  var isCSV: Bool { [.csv, .positions, .securities, .quotes].contains(self) }
  var symbol: String {
    switch self {
    case .backup: "externaldrive"
    case .xml: "doc.badge.arrow.up"
    case .pdf: "doc.richtext"
    case .csv: "tablecells"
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

  static func load(_ urls: [URL], kind: PhoneImportKind, context: ImportContext,
                   stamp: DocumentStamp, delimiter: Character, document: PortfolioDocument,
                   securityID: String) throws -> Self {
    guard let first = urls.first else { throw CancellationError() }
    let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
    defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }
    let source: Source
    switch kind {
    case .pdf:
      source = .batch(try PDFImportLoader.load(urls, context: context))
    case .csv, .flex, .positions, .securities, .quotes:
      let limit = 32 * 1_024 * 1_024
      let file = try FileHandle(forReadingFrom: first)
      defer { try? file.close() }
      guard let data = try file.read(upToCount: limit + 1), data.count <= limit,
            let text = String(data: data, encoding: .utf8) else {
        throw ViewInputError(L10n.text("Choose a UTF-8 file of at most 32 MB."))
      }
      switch kind {
      case .csv: source = .single(parseCSV(text, context: context, mapping: CSVMapping(delimiter: delimiter)))
      case .flex: source = .single(parseIBFlexXML(text, context: context))
      case .positions:
        guard let account = document.accounts.first(where: { $0.id == context.accountId }),
          let portfolio = document.portfolios.first(where: { $0.id == context.portfolioId }) else {
          throw ViewInputError(L10n.text("Choose a destination account and portfolio."))
        }
        source = .positions(parsePositionCSV(text, document: document, account: account,
          portfolio: portfolio, mapping: PositionCSVMapping(delimiter: delimiter)))
      case .securities:
        source = .securities(parseSecurityCSV(text, document: document, mapping: .init(delimiter: delimiter)))
      case .quotes:
        source = .quotes(securityID, parsePriceCSV(text, mapping: .init(delimiter: delimiter)))
      default: throw CancellationError()
      }
    case .backup, .xml:
      throw ViewInputError(L10n.text("This file does not contain a transaction preview."))
    }
    return Self(expected: stamp, filename: first.lastPathComponent, source: source)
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
    let available: Int
    if case .positions(let preview) = review.source {
      available = preview.selection(includingDuplicates: include).transactions.count
    } else {
      available = result.transactions.filter { !duplicates.contains($0.id) || include.contains($0.id) }.count
    }
    return VStack(alignment: .leading, spacing: 18) {
    PhoneMetricPair(
      first: PhoneMetric(title: L10n.text("Ready to import"), value: String(available), sensitive: false),
      second: PhoneMetric(title: L10n.text("Duplicates"), value: String(duplicates.count), sensitive: false))
    if case .batch(let batch) = review.source {
      PhoneSection(L10n.text("Selected files")) {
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
    PhoneSection(L10n.text("Transactions")) {
      if result.transactions.isEmpty {
        PhoneEmpty(title: L10n.text("No transactions to preview"), symbol: "tray")
      } else {
        PhoneCard {
          ForEach(result.transactions) { transaction in
            let security = model.security(transaction.securityId)
              ?? result.securities.first { $0.id == transaction.securityId }
            PhoneRow(title: security?.name ?? bookingLabel(transaction.type),
              detail: duplicates.contains(transaction.id) ? L10n.text("Duplicate")
                : WorkbenchFormat.dayLabel(transaction.date),
              symbol: duplicates.contains(transaction.id) ? "doc.on.doc" : "checkmark.circle",
              value: WorkbenchFormat.money(transaction.amount, transaction.currency))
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
    PhoneAction(title: L10n.text("Import selected transactions"), symbol: "tray.and.arrow.down") {
      let applied: Bool
      if case .positions(let preview) = review.source {
        applied = model.imports.commitPositionCSV(preview, includingDuplicates: include,
          expectedRevision: review.expected.revision, expectedIdentity: review.expected.identity)
      } else {
        applied = model.imports.commitImport(result, includingDuplicates: include,
          expectedRevision: review.expected.revision, expectedIdentity: review.expected.identity)
      }
      if applied { close() }
    }.disabled(hidden || available == 0 || !result.errors.isEmpty || model.stamp != review.expected)
    }
  }

  @ViewBuilder private func securityPreview(_ preview: SecurityCSVPreview) -> some View {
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
    PhoneAction(title: L10n.text("Import securities"), symbol: "tray.and.arrow.down") {
      if model.imports.commitSecurityCSV(preview, expectedRevision: review.expected.revision,
          expectedIdentity: review.expected.identity) { close() }
    }.disabled(hidden || model.stamp != review.expected || !preview.errors.isEmpty
      || (preview.created.isEmpty && preview.updates.isEmpty))
  }

  @ViewBuilder private func quotesPreview(_ preview: PriceCSVPreview, id: String) -> some View {
    if let security = model.security(id) {
      let existing = Dictionary(security.prices.map { ($0.date, $0) }, uniquingKeysWith: { _, newest in newest })
      let candidates = preview.prices.filter {
        existing[$0.date] == nil || (overwriteQuotes && existing[$0.date] != $0)
      }
      if !preview.errors.isEmpty { PhoneMessages(title: L10n.text("Import errors"), messages: preview.errors, symbol: "exclamationmark.octagon") }
      if !preview.warnings.isEmpty { PhoneMessages(title: L10n.text("Warnings"), messages: preview.warnings, symbol: "exclamationmark.triangle") }
      PhoneCard {
        PhoneRow(title: security.name, symbol: "chart.line.uptrend.xyaxis")
        Toggle(L10n.text("Replace existing quotes that differ"), isOn: $overwriteQuotes).padding(13)
        ForEach(preview.prices, id: \.date) { price in
          PhoneRow(title: WorkbenchFormat.dayLabel(price.date), value: WorkbenchFormat.quote(price.value, security.currency))
        }
      }
      PhoneAction(title: L10n.text("Import quotes"), symbol: "tray.and.arrow.down") {
        guard !hidden, model.session.requireCurrentDocument(review.expected) else { return }
        if model.session.updateDocument("Quotes imported", statusMessage: nil, { document in
          guard let index = document.securities.firstIndex(where: { $0.id == id }) else {
            throw ViewInputError(L10n.text("The security is missing."))
          }
          applyPriceCSV(candidates, to: &document.securities[index])
        }) { close() }
      }.disabled(hidden || candidates.isEmpty || model.stamp != review.expected || !preview.errors.isEmpty)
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
