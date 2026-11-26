import AppContracts
import AppInterface
import DesignSystem
import PortfolioCore
import PortfolioIO
import SwiftUI

package struct PDFImportSheetItem: Identifiable {
  package let id = UUID()
  package let batch: ImportBatchPreview
  package let document: DocumentStamp
  package let initialReview: PDFImportReview

  package init(batch: ImportBatchPreview, document: DocumentStamp, initialReview: PDFImportReview) {
    self.batch = batch
    self.document = document
    self.initialReview = initialReview
  }
}

package struct PDFImportPreviewSheet: View {
  package let item: PDFImportSheetItem
  @ObservedObject package var model: FeatureModel
  package let onCommit: () -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var review: PDFImportReview
  @State private var error: String?
  @State private var committing = false
  @State private var inspectedBooking: String?

  package init(
    item: PDFImportSheetItem, model: FeatureModel, onCommit: @escaping () -> Void,
    initialSelection: String? = nil
  ) {
    self.item = item
    self.model = model
    self.onCommit = onCommit
    _review = State(initialValue: item.initialReview)
    _inspectedBooking = State(initialValue: initialSelection)
  }

  private var stale: Bool { !model.databaseReady || item.document != DocumentStamp(model) }
  private var source: ImportPreview { review.selection.preview }
  private var selected: Set<String> { review.selection.selectedFileIds }
  private var invalidSelected: [ImportBatchFile] {
    item.batch.files.filter { selected.contains($0.id) && !$0.preview.errors.isEmpty }
  }

  package var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      PanelTitle(
        L10n.text("PDF import preview"),
        L10n.text("Review the statements and select the files to import."))
      ScrollView {
        WorkbenchColumns(minimumPrimaryWidth: 220, secondaryWidth: 740, primaryWidth: 220) {
          filesList
          VStack(alignment: .leading, spacing: 12) {
            if !invalidSelected.isEmpty {
              HStack {
                Label(
                  L10n.text("Deselect files with errors before importing."),
                  systemImage: "exclamationmark.triangle"
                )
                .font(.subheadline).foregroundStyle(WorkbenchStyle.negative)
                Spacer()
                Button(L10n.text("Deselect files with errors")) {
                  select(selected.subtracting(invalidSelected.map(\.id)))
                }
              }
            }
            messages
            if !review.duplicates.isEmpty {
              Text(
                L10n.text(
                  "%@ potential duplicates are initially deselected. Linked transactions are selected together. Changing which files are selected resets the duplicate selection.",
                  String(review.duplicates.count))
              ).font(.caption).foregroundStyle(.secondary)
            }
            if !source.transactions.isEmpty {
              PanelTitle(L10n.text("Transactions"), L10n.text("Select a row to review its details."))
              transactionsTable
              if let detail = review.bookingDetail(for: inspectedBooking), !stale {
                FinancialContent {
                  PDFImportBookingDetails(
                    detail: detail,
                    labels: BookingImportLabels(model.document, newSecurities: source.securities),
                    filenames: review.sourceFilenames(for: detail.transaction.id, files: item.batch.files),
                    embedded: true)
                }
              }
            }
          }
        }
      }.frame(maxHeight: 540)
      if stale {
        Label(
          L10n.text("The portfolio has changed since the preview. Create a new preview."),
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
            "%@ of %@ files selected · %@ transactions to import", String(selected.count),
            String(item.batch.files.count), String(review.count))
        )
        .font(.subheadline).foregroundStyle(.secondary)
        Spacer()
        Button(L10n.text("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(L10n.text("Import transactions", key: "import.applyTransactions")) { Task { await save() } }
          .disabled(committing)
          .keyboardShortcut(.defaultAction)
          .cockpitProminentButtonStyle().disabled(stale || !review.canImport)
      }
    }.padding(WorkbenchStyle.panelInset).frame(width: 1030)
  }

  private var filesList: some View {
    Panel {
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          PanelTitle(L10n.text("Selected PDF files"))
          ForEach(item.batch.files) { file in
            VStack(alignment: .leading, spacing: 5) {
              Toggle(
                file.filename,
                isOn: Binding(
                  get: { selected.contains(file.id) },
                  set: { include in
                    var ids = selected
                    if include { ids.insert(file.id) } else { ids.remove(file.id) }
                    select(ids)
                  })
              ).toggleStyle(.checkbox).help(file.filename)
              Text(fileStatus(file).text).font(.caption).foregroundStyle(fileStatus(file).color)
              Text(L10n.text("%@ transactions", String(file.preview.transactions.count)))
                .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
          }
        }.padding(12)
      }.frame(height: 420)
    }
  }

  private func fileStatus(_ file: ImportBatchFile) -> (text: String, color: Color) {
    if !selected.contains(file.id) { return (L10n.text("Deselected"), .secondary) }
    if !file.preview.errors.isEmpty { return (L10n.text("Error"), WorkbenchStyle.negative) }
    if file.preview.transactions.isEmpty { return (L10n.text("No transactions"), .secondary) }
    return (L10n.text("Ready"), WorkbenchStyle.teal)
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
          DataWarnings(title: L10n.text("File errors"), messages: errors)
          DataWarnings(title: L10n.text("Import notes"), messages: warnings)
        }
      }.frame(height: errors.isEmpty || warnings.isEmpty ? 82 : 110)
    }
  }

  private var transactionsTable: some View {
    let labels = BookingImportLabels(model.document, newSecurities: source.securities)
    return SortableTable(source.transactions, selection: $inspectedBooking) { sort in
      TableColumn(
        L10n.text("File"),
        sortUsing: sort.text(
          "file",
          { review.sourceFilenames(for: $0.id, files: item.batch.files).joined(separator: ", ") })
      ) { row in
        let files = review.sourceFilenames(for: row.id, files: item.batch.files)
        Text(files.isEmpty ? "—" : files.joined(separator: ", ")).lineLimit(1)
          .help(files.joined(separator: "\n"))
      }.width(min: 85, ideal: 95)
      TableColumn(L10n.text("Date"), sortUsing: sort.text("date", { $0.date })) { row in
        Text(WorkbenchFormat.dayLabel(row.date))
      }.width(min: 70, ideal: 74)
      TableColumn(L10n.text("Type"), sortUsing: sort.text("type", { bookingLabel($0.type) })) {
        row in Text(bookingLabel(row.type)).lineLimit(1)
      }.width(min: 65, ideal: 70)
      TableColumn(
        L10n.text("Account / Portfolio"), sortUsing: sort.text("owner", { labels.owner($0) })
      ) { row in
        let owner = labels.owner(row)
        Text(owner).lineLimit(1).truncationMode(.middle).help(owner)
      }.width(min: 80, ideal: 95)
      TableColumn(
        L10n.text("Security"), sortUsing: sort.text("security", { labels.security($0.securityId) })
      ) { row in
        Text(labels.security(row.securityId)).lineLimit(1)
      }.width(min: 90, ideal: 105)
      TableColumn(L10n.text("Amount"), sortUsing: sort.decimal("amount", { $0.amount })) { row in
        Text(WorkbenchFormat.money(row.amount, row.currency)).monospacedDigit()
      }.width(min: 79)
      TableColumn(
        L10n.text("Import"),
        sortUsing: sort.text(
          "import",
          { review.duplicates.contains($0.id) ? L10n.text("Duplicate") : L10n.text("New") })
      ) { row in
        if review.duplicates.contains(row.id) {
          Toggle(
            L10n.text("Duplicate"),
            isOn: Binding(
              get: { review.includedDuplicates.contains(row.id) },
              set: { review.setDuplicate(row.id, included: $0) })
          ).toggleStyle(.checkbox)
        } else {
          Text(L10n.text("New")).foregroundStyle(WorkbenchStyle.teal)
        }
      }.width(min: 82, ideal: 95)
    }
    .accessibilityLabel(Text(L10n.text("Transaction preview with source files")))
    .accessibilityHint(Text(L10n.text("Select a row to open its transaction details.")))
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(height: tableHeight(source.transactions.count, maxHeight: 260))
  }

  private func select(_ ids: Set<String>) {
    guard ids != selected else { return }
    review = PDFImportReview(item.batch, including: ids, findDuplicates: model.duplicateImportIds)
    if review.bookingDetail(for: inspectedBooking) == nil {
      inspectedBooking = nil
    }
    error = nil
  }

  private func save() async {
    guard !stale, review.canImport, !committing else { return }
    committing = true
    defer { committing = false }
    if await model.commitImportInBackground(
      source, includingDuplicates: review.includedDuplicates,
      expected: item.document)
    {
      onCommit()
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}

package struct PDFImportBookingDetails: View {
  package let detail: PDFImportBookingDetail
  package let labels: BookingImportLabels
  package let filenames: [String]
  package var embedded = false

  package var body: some View {
    let booking = detail.transaction
    let time = WorkbenchFormat.transactionTime(booking.date)
    ScrollView {
      VStack(alignment: .leading, spacing: 9) {
        PanelTitle(bookingLabel(booking.type), filenames.joined(separator: " · "))
        LabeledContent(L10n.text("Transaction destination"), value: labels.owner(booking))
        LabeledContent(
          L10n.text("Date"),
          value: [WorkbenchFormat.dayLabel(booking.date), time]
            .filter { !$0.isEmpty }.joined(separator: " · "))
        LabeledContent(
          L10n.text("Amount"), value: WorkbenchFormat.money(booking.amount, booking.currency))
        if let security = booking.securityId {
          LabeledContent(L10n.text("Security"), value: labels.security(security))
        }
        if let exDate = booking.exDate {
          LabeledContent(L10n.text("Ex-date"), value: WorkbenchFormat.dayLabel(exDate))
        }
        if let trade = detail.trade {
          if !booking.units.isEmpty { components(of: booking) }
          Divider()
          Text(L10n.text("Share count and additional amounts for the securities transaction")).font(
            .subheadline.weight(.semibold))
          components(of: trade)
        } else {
          components(of: booking)
        }
        if booking.crossEntryId != nil {
          Divider()
          Text(L10n.text("Counter transaction")).font(.subheadline.weight(.semibold))
          if detail.counterparts.isEmpty {
            Text(L10n.text("The counter transaction is missing from this preview."))
              .foregroundStyle(.secondary)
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
    .frame(width: embedded ? nil : 420, height: embedded ? 200 : 320)
  }

  @ViewBuilder private func components(of booking: PortfolioCore.Transaction) -> some View {
    if booking.securityId != nil {
      LabeledContent(
        L10n.text("Number of shares"),
        value: WorkbenchFormat.decimal(booking.shares) == 0
          ? "—" : WorkbenchFormat.number(booking.shares))
    }
    if booking.units.isEmpty {
      Text(L10n.text("The preview has no additional amounts.")).foregroundStyle(.secondary)
    }
    ForEach(Array(booking.units.enumerated()), id: \.offset) { _, unit in
      LabeledContent(unitTitle(unit.type), value: WorkbenchFormat.money(unit.amount, unit.currency))
      if let foreign = unit.forexCurrency, let amount = unit.forexAmount {
        LabeledContent(
          unit.type == "GROSS_VALUE"
            ? L10n.text("Gross value in foreign currency") : L10n.text("Original amount"),
          value: WorkbenchFormat.money(amount, foreign))
      }
      if let rate = PDFImportBookingDetail.exchangeRateLabel(unit) {
        LabeledContent(L10n.text("Exchange rate"), value: rate)
      }
    }
  }

  private func unitTitle(_ type: String) -> String {
    switch type {
    case "FEE": L10n.text("Fee")
    case "TAX": L10n.text("Tax")
    case "GROSS_VALUE": L10n.text("Gross Amount")
    default: type
    }
  }

  package init(
    detail: PDFImportBookingDetail, labels: BookingImportLabels, filenames: [String],
    embedded: Bool = false
  ) {
    self.detail = detail
    self.labels = labels
    self.filenames = filenames
    self.embedded = embedded
  }
}
