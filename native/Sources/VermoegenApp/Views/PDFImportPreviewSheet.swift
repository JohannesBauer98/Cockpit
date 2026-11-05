import PortfolioIO
import SwiftUI

struct PDFImportSheetItem: Identifiable {
  let id = UUID()
  let batch: ImportBatchPreview
  let document: DocumentStamp
  let initialReview: PDFImportReview
}

struct PDFImportPreviewSheet: View {
  let item: PDFImportSheetItem
  @ObservedObject var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @State private var review: PDFImportReview
  @State private var error: String?

  init(item: PDFImportSheetItem, model: AppModel) {
    self.item = item
    self.model = model
    _review = State(initialValue: item.initialReview)
  }

  private var stale: Bool { !model.databaseReady || item.document != DocumentStamp(model) }
  private var source: ImportPreview { review.selection.preview }
  private var selected: Set<String> { review.selection.selectedFileIds }
  private var invalidSelected: [ImportBatchFile] {
    item.batch.files.filter { selected.contains($0.id) && !$0.preview.errors.isEmpty }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("PDF-Importvorschau").font(.title2.weight(.semibold))
      Text("Prüfe die Belege und wähle aus, welche Dateien du übernehmen möchtest.")
        .font(.subheadline).foregroundStyle(.secondary)
      filesTable
      if !invalidSelected.isEmpty {
        HStack {
          Label(
            "Wähle fehlerhafte Dateien vor der Übernahme ab.",
            systemImage: "exclamationmark.triangle"
          )
          .font(.caption).foregroundStyle(.red)
          Spacer()
          Button("Fehlerhafte Dateien abwählen") {
            select(selected.subtracting(invalidSelected.map(\.id)))
          }
        }
      }
      messages
      if !review.duplicates.isEmpty {
        Text(
          "\(review.duplicates.count) mögliche Dubletten sind zunächst abgewählt. Verknüpfte Buchungen werden gemeinsam ausgewählt. Eine Änderung der Dateiauswahl setzt die Dublettenauswahl zurück."
        ).font(.caption).foregroundStyle(.secondary)
      }
      if !source.transactions.isEmpty { transactionsTable }
      if stale {
        Text("Das Portfolio wurde seit der Vorschau geändert. Erstelle eine neue Vorschau.")
          .font(.caption).foregroundStyle(.red)
      }
      if let error { Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
      HStack {
        Text(
          "\(selected.count) von \(item.batch.files.count) Dateien ausgewählt · \(review.count) Buchungen zur Übernahme"
        )
        .font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button("Abbrechen", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Buchungen übernehmen", action: save).keyboardShortcut(.defaultAction)
          .buttonStyle(.borderedProminent).disabled(stale || !review.canImport)
      }
    }.padding(16).frame(width: 870)
  }

  private var filesTable: some View {
    Table(item.batch.files) {
      TableColumn("Auswahl") { file in
        Toggle(
          "\(file.filename) berücksichtigen",
          isOn: Binding(
            get: { selected.contains(file.id) },
            set: { include in
              var ids = selected
              if include { ids.insert(file.id) } else { ids.remove(file.id) }
              select(ids)
            })
        ).toggleStyle(.checkbox).labelsHidden()
      }.width(55)
      TableColumn("Datei") { file in
        Text(file.filename).lineLimit(1).help(file.filename)
      }.width(min: 180)
      TableColumn("Status") { file in
        let status = fileStatus(file)
        Text(status.text).foregroundStyle(status.color)
      }.width(min: 130, ideal: 155)
      TableColumn("Eingelesen") { file in
        Text(file.preview.errors.isEmpty ? String(file.preview.transactions.count) : "—")
          .monospacedDigit()
      }.width(min: 70, ideal: 80)
    }
    .accessibilityLabel("Ausgewählte PDF-Dateien")
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(height: tableHeight(item.batch.files.count, maxHeight: 170))
  }

  private func fileStatus(_ file: ImportBatchFile) -> (text: String, color: Color) {
    if !selected.contains(file.id) { return ("Abgewählt", .secondary) }
    if !file.preview.errors.isEmpty { return ("Fehler", .red) }
    if file.preview.transactions.isEmpty { return ("Keine Buchungen", .secondary) }
    return ("Bereit", WorkbenchStyle.teal)
  }

  @ViewBuilder private var messages: some View {
    let fileErrors = item.batch.files.flatMap { file in
      file.preview.errors.map { "\(file.filename): \($0)" }
    }
    let assemblyErrors = source.errors.filter { !fileErrors.contains($0) }
    let errors = fileErrors + assemblyErrors
    let warnings = source.warnings
    if !errors.isEmpty || !warnings.isEmpty {
      ScrollView {
        VStack(alignment: .leading, spacing: 6) {
          DataWarnings(title: "Dateifehler", messages: errors)
          DataWarnings(title: "Importhinweise", messages: warnings)
        }
      }.frame(height: errors.isEmpty || warnings.isEmpty ? 82 : 110)
    }
  }

  private var transactionsTable: some View {
    let names = ledgerNames(model.document).merging(
      Dictionary(
        source.securities.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    ) { first, _ in first }
    return Table(source.transactions) {
      TableColumn("Datei") { row in
        let files = review.sourceFilenames(for: row.id, files: item.batch.files)
        Text(files.isEmpty ? "—" : files.joined(separator: ", ")).lineLimit(1)
          .help(files.joined(separator: "\n"))
      }.width(min: 100, ideal: 135)
      TableColumn("Datum") { row in Text(WorkbenchFormat.dayLabel(row.date)) }.width(min: 74)
      TableColumn("Art") { row in Text(bookingLabel(row.type)).lineLimit(1) }.width(min: 77)
      TableColumn("Konto / Depot") { row in Text(names[row.ownerId] ?? "—").lineLimit(1) }.width(
        min: 80)
      TableColumn("Wertpapier") { row in
        Text(row.securityId.flatMap { names[$0] } ?? "—").lineLimit(1)
      }.width(min: 95)
      TableColumn("Betrag") { row in
        Text(WorkbenchFormat.money(row.amount, row.currency)).monospacedDigit()
      }.width(min: 79)
      TableColumn("Übernahme") { row in
        if review.duplicates.contains(row.id) {
          Toggle(
            "Dublette",
            isOn: Binding(
              get: { review.includedDuplicates.contains(row.id) },
              set: { review.setDuplicate(row.id, included: $0) })
          ).toggleStyle(.checkbox)
        } else {
          Text("Neu").foregroundStyle(WorkbenchStyle.teal)
        }
      }.width(min: 82, ideal: 95)
    }
    .accessibilityLabel("Buchungsvorschau mit Quelldateien")
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(height: tableHeight(source.transactions.count, maxHeight: 260))
  }

  private func select(_ ids: Set<String>) {
    guard ids != selected else { return }
    review = PDFImportReview(item.batch, including: ids, findDuplicates: model.duplicateImportIds)
    error = nil
  }

  private func save() {
    guard !stale, review.canImport else { return }
    if model.commitImport(
      source, includingDuplicates: review.includedDuplicates,
      expectedRevision: item.document.revision, expectedIdentity: item.document.identity)
    {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}
