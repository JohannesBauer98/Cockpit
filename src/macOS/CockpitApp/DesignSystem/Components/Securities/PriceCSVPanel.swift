import AppContracts
import AppInterface
import AppKit
import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI
import UniformTypeIdentifiers

package struct PriceCSVControls: View {
  package let security: Security
  @ObservedObject package var model: FeatureModel
  @State private var importing = false

  package var body: some View {
    Menu {
      Button(L10n.text("Import historical quotes from CSV …")) { importing = true }
      Button(L10n.text("Export historical quotes as CSV …"), action: export).disabled(
        security.prices.isEmpty)
    } label: {
      Label(L10n.text("Quote file"), systemImage: "doc.text")
    }.fixedSize()
      .sheet(isPresented: $importing) {
        FinancialPreview { PriceCSVSheet(securityId: security.id, model: model) }
      }
  }

  private func export() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.commaSeparatedText]
    panel.nameFieldStringValue = "Kurse.csv"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      let quotes = security.prices
      try exportPriceCSV(quotes).write(to: url, atomically: true, encoding: .utf8)
      model.status = L10n.text("%@ quotes exported", String(quotes.count))
    } catch { model.error = error.localizedDescription }
  }

  package init(security: Security, model: FeatureModel) {
    self.security = security
    self.model = model
  }
}

package struct PriceCSVSheet: View {
  package let securityId: String
  @ObservedObject package var model: FeatureModel
  @Environment(\.dismiss) private var dismiss
  @State private var url: URL?
  @State private var dateColumn = "Datum"
  @State private var closeColumn = "Kurs"
  @State private var delimiter = ""
  @State private var decimalSeparator = ""
  @State private var replace = false
  @State private var loading = false
  @State private var committing = false
  @State private var document: DocumentStamp?
  @State private var preview: PriceCSVPreview?
  @State private var error: String?

  private struct MappingKey: Equatable {
    let dateColumn: String
    let closeColumn: String
    let delimiter: String
    let decimalSeparator: String
  }

  private struct ImportRow: Identifiable {
    enum Status { case new, changed, identical }
    var id: String { price.date }
    let price: Price
    let previous: Price?
    var status: Status {
      guard let previous else { return .new }
      return WorkbenchFormat.decimal(previous.value) == WorkbenchFormat.decimal(price.value)
        ? .identical : .changed
    }
  }

  private var security: Security? { model.document.securities.first { $0.id == securityId } }
  private var mappingKey: MappingKey {
    MappingKey(
      dateColumn: dateColumn, closeColumn: closeColumn, delimiter: delimiter,
      decimalSeparator: decimalSeparator)
  }
  private var rows: [ImportRow] {
    guard let security, let preview else { return [] }
    let existing = Dictionary(
      security.prices.map { ($0.date, $0) }, uniquingKeysWith: { _, newest in newest })
    return preview.prices.map { ImportRow(price: $0, previous: existing[$0.date]) }
  }

  package var body: some View {
    let rows = rows
    let count = rows.filter { $0.status == .new || (replace && $0.status == .changed) }.count
    VStack(alignment: .leading, spacing: 12) {
      PanelTitle(L10n.text("Import historical quotes from CSV"), security?.name)
      HStack {
        Button(L10n.text("Choose file …"), action: chooseFile).disabled(loading)
        if let url { Text(url.lastPathComponent).lineLimit(1).help(url.lastPathComponent) }
        Spacer()
        Button(L10n.text("Create preview"), action: prepare).disabled(url == nil || loading)
        if loading { ProgressView().controlSize(.small) }
      }
      DisclosureGroup(L10n.text("CSV columns and separators")) {
        VStack {
          HStack {
            TextField(L10n.text("Date Column"), text: $dateColumn)
            TextField(L10n.text("Quote Column"), text: $closeColumn)
          }
          HStack {
            Picker(L10n.text("Column separator"), selection: $delimiter) {
              Text(L10n.text("Automatic")).tag("")
              Text(L10n.text("Semicolon")).tag(";")
              Text(L10n.text("Comma")).tag(",")
              Text(L10n.text("Tab")).tag("\t")
            }
            Picker(L10n.text("Decimal separator"), selection: $decimalSeparator) {
              Text(L10n.text("Automatic")).tag("")
              Text(L10n.text("Comma")).tag(",")
              Text(L10n.text("Dot")).tag(".")
            }
          }
        }.padding(.top, 7).disabled(loading)
      }
      if let error {
        Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red).font(.subheadline)
      }
      if let preview {
        DataWarnings(title: L10n.text("Import errors"), messages: preview.errors)
        DataWarnings(title: L10n.text("Import notes"), messages: preview.warnings)
        if !rows.isEmpty { priceTable(rows) }
        if rows.contains(where: { $0.status == .changed }) {
          Toggle(L10n.text("Replace existing quotes that differ"), isOn: $replace)
        }
        if document != DocumentStamp(model) {
          Text(L10n.text("The portfolio has changed since the preview. Create a new preview."))
            .font(
              .caption
            ).foregroundStyle(.secondary)
        }
      }
      HStack {
        if preview != nil {
          Text(L10n.text("%@ quotes to import", String(count))).font(.caption).foregroundStyle(
            .secondary)
        }
        Spacer()
        Button(L10n.text("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(L10n.text("Import quotes")) { Task { await commit() } }.cockpitProminentButtonStyle()
          .disabled(committing)
          .keyboardShortcut(
            .defaultAction
          )
          .disabled(
            count == 0 || loading || preview?.errors.isEmpty != true
              || document != DocumentStamp(model))
      }
    }.padding(16).frame(width: 625)
      .onChange(of: mappingKey) { _, _ in clearPreview() }
  }

  private func priceImportStatus(_ row: ImportRow) -> String {
    switch row.status {
    case .new: L10n.text("New")
    case .changed: replace ? L10n.text("Replace") : L10n.text("Skip")
    case .identical: L10n.text("Identical")
    }
  }

  private func priceTable(_ rows: [ImportRow]) -> some View {
    let currency = security?.currency ?? model.document.baseCurrency
    return SortableTable(rows) { sort in
      TableColumn(L10n.text("Date"), sortUsing: sort.text("date", { $0.price.date })) { row in
        Text(WorkbenchFormat.dayLabel(row.price.date)).monospacedDigit()
      }.width(min: 82)
      TableColumn(
        L10n.text("CSV quote"),
        sortUsing: sort.decimal("quote", financial: false, { $0.price.value })
      ) { row in
        Text(WorkbenchFormat.number(row.price.value)).monospacedDigit()
      }.width(min: 87)
      TableColumn(
        L10n.text("Existing quote"),
        sortUsing: sort.decimal("previous", financial: false, { $0.previous?.value })
      ) { row in
        Text(WorkbenchFormat.number(row.previous?.value)).monospacedDigit()
      }.width(min: 106)
      TableColumn(
        L10n.text("Import"), sortUsing: sort.text("import", { row in priceImportStatus(row) })
      ) { row in
        switch row.status {
        case .new: Text(L10n.text("New")).foregroundStyle(WorkbenchStyle.teal)
        case .changed:
          Text(replace ? L10n.text("Replace") : L10n.text("Skip")).foregroundStyle(.secondary)
        case .identical: Text(L10n.text("Identical")).foregroundStyle(.secondary)
        }
      }.width(min: 95)
    }.tableStyle(.inset(alternatesRowBackgrounds: true))
      .accessibilityLabel(Text(L10n.text("Quote preview in %@", currency)))
      .frame(height: tableHeight(rows.count, maxHeight: 280))
  }

  private func chooseFile() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText]
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK else { return }
    url = panel.url
    clearPreview()
  }

  private func clearPreview() {
    preview = nil
    document = nil
    replace = false
    error = nil
  }

  private func prepare() {
    guard let url, !loading else { return }
    clearPreview()
    let mapping = PriceCSVMapping(
      dateColumn: optional(dateColumn) ?? "Datum",
      closeColumn: optional(closeColumn) ?? "Kurs",
      delimiter: delimiter.first,
      decimalSeparator: decimalSeparator.first
    )
    let expected = DocumentStamp(model)
    loading = true
    Task {
      do {
        let result = try await Task.detached {
          guard try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 <= 64 * 1024 * 1024
          else {
            throw ViewInputError(L10n.text("The file is too large."))
          }
          return parsePriceCSV(try String(contentsOf: url, encoding: .utf8), mapping: mapping)
        }.value
        if DocumentStamp(model) == expected {
          preview = result
          document = expected
        } else {
          error = L10n.text(
            "The portfolio changed while the file was being read. Create a new preview.")
        }
      } catch let failure { error = failure.localizedDescription }
      loading = false
    }
  }

  private func commit() async {
    guard !committing, let preview, preview.errors.isEmpty, document == DocumentStamp(model)
    else { return }
    let candidates = rows.filter { $0.status == .new || (replace && $0.status == .changed) }.map(
      \.price)
    guard !candidates.isEmpty else { return }
    let id = securityId
    committing = true
    defer { committing = false }
    if await model.updateDocumentInBackground(
      "\(candidates.count) Kurse importiert",
      { document in
        guard let index = document.securities.firstIndex(where: { $0.id == id }) else {
          throw ViewInputError(L10n.text("The security is missing."))
        }
        applyPriceCSV(candidates, to: &document.securities[index])
      })
    {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }

  package init(securityId: String, model: FeatureModel) {
    self.securityId = securityId
    self.model = model
  }
}
