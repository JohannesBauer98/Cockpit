import PortfolioCore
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
  let onCommit: () -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var review: PDFImportReview
  @State private var error: String?
  @State private var inspectedBooking: String?
  @State private var showingDetails = false

  init(item: PDFImportSheetItem, model: AppModel, onCommit: @escaping () -> Void) {
    self.item = item
    self.model = model
    self.onCommit = onCommit
    _review = State(initialValue: item.initialReview)
  }

  private var stale: Bool { !model.databaseReady || item.document != DocumentStamp(model) }
  private var source: ImportPreview { review.selection.preview }
  private var selected: Set<String> { review.selection.selectedFileIds }
  private var invalidSelected: [ImportBatchFile] {
    item.batch.files.filter { selected.contains($0.id) && !$0.preview.errors.isEmpty }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      PanelTitle(
        L10n.text("PDF-Importvorschau"),
        L10n.text("Prüfe die Belege und wähle aus, welche Dateien du übernehmen möchtest."))
      filesTable
      if !invalidSelected.isEmpty {
        HStack {
          Label(
            L10n.text("Wähle fehlerhafte Dateien vor der Übernahme ab."),
            systemImage: "exclamationmark.triangle"
          )
          .font(.subheadline).foregroundStyle(WorkbenchStyle.negative)
          Spacer()
          Button(L10n.text("Fehlerhafte Dateien abwählen")) {
            select(selected.subtracting(invalidSelected.map(\.id)))
          }
        }
      }
      messages
      if !review.duplicates.isEmpty {
        Text(
          L10n.text(
            "%@ mögliche Dubletten sind zunächst abgewählt. Verknüpfte Buchungen werden gemeinsam ausgewählt. Eine Änderung der Dateiauswahl setzt die Dublettenauswahl zurück.",
            String(review.duplicates.count))
        ).font(.caption).foregroundStyle(.secondary)
      }
      if !source.transactions.isEmpty {
        detailsToolbar
        transactionsTable
      }
      if stale {
        Label(
          L10n.text("Das Portfolio wurde seit der Vorschau geändert. Erstelle eine neue Vorschau."),
          systemImage: "exclamationmark.circle"
        ).font(.subheadline).foregroundStyle(WorkbenchStyle.negative)
      }
      if let error {
        Text(error).font(.subheadline).foregroundStyle(WorkbenchStyle.negative)
          .textSelection(.enabled)
      }
      Divider()
      HStack(spacing: 8) {
        Text(
          L10n.text(
            "%@ von %@ Dateien ausgewählt · %@ Buchungen zur Übernahme", String(selected.count),
            String(item.batch.files.count), String(review.count))
        )
        .font(.subheadline).foregroundStyle(.secondary)
        Spacer()
        Button(L10n.text("Abbrechen"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(L10n.text("Buchungen übernehmen"), action: save).keyboardShortcut(.defaultAction)
          .buttonStyle(.borderedProminent).disabled(stale || !review.canImport)
      }
    }.padding(WorkbenchStyle.panelInset).frame(width: 870)
  }

  private var filesTable: some View {
    Table(item.batch.files) {
      TableColumn(L10n.text("Auswahl")) { file in
        Toggle(
          L10n.text("%@ berücksichtigen", file.filename),
          isOn: Binding(
            get: { selected.contains(file.id) },
            set: { include in
              var ids = selected
              if include { ids.insert(file.id) } else { ids.remove(file.id) }
              select(ids)
            })
        ).toggleStyle(.checkbox).labelsHidden()
      }.width(55)
      TableColumn(L10n.text("Datei")) { file in
        Text(file.filename).lineLimit(1).help(file.filename)
      }.width(min: 180)
      TableColumn(L10n.text("Status")) { file in
        let status = fileStatus(file)
        Text(status.text).foregroundStyle(status.color)
      }.width(min: 130, ideal: 155)
      TableColumn(L10n.text("Eingelesen")) { file in
        Text(file.preview.errors.isEmpty ? String(file.preview.transactions.count) : "—")
          .monospacedDigit()
      }.width(min: 70, ideal: 80)
    }
    .accessibilityLabel(Text(L10n.text("Ausgewählte PDF-Dateien")))
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(height: tableHeight(item.batch.files.count, maxHeight: 170))
  }

  private func fileStatus(_ file: ImportBatchFile) -> (text: String, color: Color) {
    if !selected.contains(file.id) { return (L10n.text("Abgewählt"), .secondary) }
    if !file.preview.errors.isEmpty { return (L10n.text("Fehler"), WorkbenchStyle.negative) }
    if file.preview.transactions.isEmpty { return (L10n.text("Keine Buchungen"), .secondary) }
    return (L10n.text("Bereit"), WorkbenchStyle.teal)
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
          DataWarnings(title: L10n.text("Dateifehler"), messages: errors)
          DataWarnings(title: L10n.text("Importhinweise"), messages: warnings)
        }
      }.frame(height: errors.isEmpty || warnings.isEmpty ? 82 : 110)
    }
  }

  private var transactionsTable: some View {
    let labels = BookingImportLabels(model.document, newSecurities: source.securities)
    return Table(source.transactions, selection: $inspectedBooking) {
      TableColumn(L10n.text("Datei")) { row in
        let files = review.sourceFilenames(for: row.id, files: item.batch.files)
        Text(files.isEmpty ? "—" : files.joined(separator: ", ")).lineLimit(1)
          .help(files.joined(separator: "\n"))
      }.width(min: 100, ideal: 135)
      TableColumn(L10n.text("Datum")) { row in Text(WorkbenchFormat.dayLabel(row.date)) }.width(min: 74)
      TableColumn(L10n.text("Art")) { row in Text(bookingLabel(row.type)).lineLimit(1) }.width(min: 77)
      TableColumn(L10n.text("Konto / Depot")) { row in
        let owner = labels.owner(row)
        Text(owner).lineLimit(1).truncationMode(.middle).help(owner)
      }.width(min: 80, ideal: 140)
      TableColumn(L10n.text("Wertpapier")) { row in
        Text(labels.security(row.securityId)).lineLimit(1)
      }.width(min: 95)
      TableColumn(L10n.text("Betrag")) { row in
        Text(WorkbenchFormat.money(row.amount, row.currency)).monospacedDigit()
      }.width(min: 79)
      TableColumn(L10n.text("Übernahme")) { row in
        if review.duplicates.contains(row.id) {
          Toggle(
            L10n.text("Dublette"),
            isOn: Binding(
              get: { review.includedDuplicates.contains(row.id) },
              set: { review.setDuplicate(row.id, included: $0) })
          ).toggleStyle(.checkbox)
        } else {
          Text(L10n.text("Neu")).foregroundStyle(WorkbenchStyle.teal)
        }
      }.width(min: 82, ideal: 95)
    }
    .accessibilityLabel(Text(L10n.text("Buchungsvorschau mit Quelldateien")))
    .accessibilityHint(Text(L10n.text("Wähle eine Zeile aus, um ihre Buchungsdetails zu öffnen.")))
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(height: tableHeight(source.transactions.count, maxHeight: 260))
  }

  private var detailsToolbar: some View {
    let detail = review.bookingDetail(for: inspectedBooking)
    return PanelTitle(
      title: L10n.text("Buchungen"), subtitle: L10n.text("Wähle eine Zeile aus, um ihre Details zu prüfen.")
    ) {
      Button {
        showingDetails = true
      } label: {
        Label(L10n.text("Buchungsdetails"), systemImage: "info.circle")
      }
      .disabled(detail == nil || stale)
      .popover(isPresented: $showingDetails) {
        if let detail, !stale {
          PDFImportBookingDetails(
            detail: detail,
            labels: BookingImportLabels(model.document, newSecurities: source.securities),
            filenames: review.sourceFilenames(for: detail.transaction.id, files: item.batch.files))
        }
      }
    }
    .onChange(of: stale) { _, isStale in
      if isStale { showingDetails = false }
    }
  }

  private func select(_ ids: Set<String>) {
    guard ids != selected else { return }
    review = PDFImportReview(item.batch, including: ids, findDuplicates: model.duplicateImportIds)
    if review.bookingDetail(for: inspectedBooking) == nil {
      inspectedBooking = nil
      showingDetails = false
    }
    error = nil
  }

  private func save() {
    guard !stale, review.canImport else { return }
    if model.commitImport(
      source, includingDuplicates: review.includedDuplicates,
      expectedRevision: item.document.revision, expectedIdentity: item.document.identity)
    {
      onCommit()
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}

private struct PDFImportBookingDetails: View {
  let detail: PDFImportBookingDetail
  let labels: BookingImportLabels
  let filenames: [String]

  var body: some View {
    let booking = detail.transaction
    let time = WorkbenchFormat.transactionTime(booking.date)
    ScrollView {
      VStack(alignment: .leading, spacing: 9) {
        PanelTitle(bookingLabel(booking.type), filenames.joined(separator: " · "))
        LabeledContent(L10n.text("Buchungsziel"), value: labels.owner(booking))
        LabeledContent(
          L10n.text("Datum"),
          value: [WorkbenchFormat.dayLabel(booking.date), time]
            .filter { !$0.isEmpty }.joined(separator: " · "))
        LabeledContent(L10n.text("Betrag"), value: WorkbenchFormat.money(booking.amount, booking.currency))
        if let security = booking.securityId {
          LabeledContent(L10n.text("Wertpapier"), value: labels.security(security))
        }
        if let exDate = booking.exDate {
          LabeledContent(L10n.text("Ex-Datum"), value: WorkbenchFormat.dayLabel(exDate))
        }
        if let trade = detail.trade {
          if !booking.units.isEmpty { components(of: booking) }
          Divider()
          Text(L10n.text("Stückzahl und Zusatzbeträge der Depotbuchung")).font(.subheadline.weight(.semibold))
          components(of: trade)
        } else {
          components(of: booking)
        }
        if booking.crossEntryId != nil {
          Divider()
          Text(L10n.text("Gegenbuchung")).font(.subheadline.weight(.semibold))
          if detail.counterparts.isEmpty {
            Text(L10n.text("In dieser Vorschau fehlt die Gegenbuchung.")).foregroundStyle(.secondary)
          }
          ForEach(detail.counterparts) { counterpart in
            LabeledContent(
              "\(bookingLabel(counterpart.type)) · \(labels.owner(counterpart))",
              value: WorkbenchFormat.money(counterpart.amount, counterpart.currency))
          }
        }
      }
      .font(.subheadline)
      .textSelection(.enabled)
      .padding(15)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(width: 420, height: 320)
  }

  @ViewBuilder private func components(of booking: PortfolioCore.Transaction) -> some View {
    if booking.securityId != nil {
      LabeledContent(
        L10n.text("Stückzahl"),
        value: WorkbenchFormat.decimal(booking.shares) == 0
          ? "—" : WorkbenchFormat.number(booking.shares))
    }
    if booking.units.isEmpty {
      Text(L10n.text("Die Vorschau enthält keine Zusatzbeträge.")).foregroundStyle(.secondary)
    }
    ForEach(Array(booking.units.enumerated()), id: \.offset) { _, unit in
      LabeledContent(unitTitle(unit.type), value: WorkbenchFormat.money(unit.amount, unit.currency))
      if let foreign = unit.forexCurrency, let amount = unit.forexAmount {
        LabeledContent(
          unit.type == "GROSS_VALUE" ? L10n.text("Brutto in Fremdwährung") : L10n.text("Ursprungsbetrag"),
          value: WorkbenchFormat.money(amount, foreign))
      }
      if let rate = PDFImportBookingDetail.exchangeRateLabel(unit) {
        LabeledContent(L10n.text("Wechselkurs"), value: rate)
      }
    }
  }

  private func unitTitle(_ type: String) -> String {
    switch type {
    case "FEE": L10n.text("Gebühr")
    case "TAX": L10n.text("Steuer")
    case "GROSS_VALUE": L10n.text("Bruttobetrag")
    default: type
    }
  }
}
