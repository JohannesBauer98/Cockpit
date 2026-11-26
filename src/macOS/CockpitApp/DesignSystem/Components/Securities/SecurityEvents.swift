import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import SwiftUI

package struct SecurityEventsPanel: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  package let security: Security
  @ObservedObject package var model: FeatureModel
  @State private var splitting = false
  @State private var note: NoteSelection?

  private struct NoteSelection: Identifiable {
    let id = UUID()
    var original: SecurityNoteReference? = nil
  }

  package var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(
          title: L10n.text("Security Events"),
          subtitle: L10n.text("Distributions, notes and stock splits")
        ) {
          dividendAction
          Button {
            note = NoteSelection()
          } label: {
            Label(L10n.text("Add note"), systemImage: "note.text.badge.plus")
          }
          Button {
            splitting = true
          } label: {
            Label(L10n.text("Record stock split"), systemImage: "arrow.branch")
          }
        }
        DividendUpdateStatus(model: model)
        let dividends = DividendEventRow.rows(security.events ?? [])
        let events = (security.events ?? []).enumerated().filter {
          $0.element.type != "DIVIDEND_PAYMENT"
        }.sorted {
          $0.element.date == $1.element.date
            ? $0.offset < $1.offset : $0.element.date > $1.element.date
        }
        if !dividends.isEmpty { dividendTable(dividends) }
        if events.isEmpty && dividends.isEmpty {
          Text(L10n.text("No events recorded for this security.")).font(.subheadline)
            .foregroundStyle(.secondary)
        } else {
          ForEach(events, id: \.offset) { index, event in
            Divider()
            HStack(alignment: .firstTextBaseline, spacing: 10) {
              Text(WorkbenchFormat.dayLabel(event.date)).monospacedDigit().frame(
                width: 88, alignment: .leading)
              VStack(alignment: .leading, spacing: 3) {
                Text(eventTitle(event.type)).fontWeight(.medium)
                if !hidesFinancialValues, let details = event.details, !details.isEmpty {
                  Text(details).foregroundStyle(.secondary)
                }
              }
              Spacer()
              if let amount = event.amount {
                FinancialValue(WorkbenchFormat.money(amount, event.currency ?? security.currency))
                  .monospacedDigit()
              }
              if isEditableSecurityNote(event) {
                EditButton(
                  label: L10n.text("Edit note from %@", WorkbenchFormat.dayLabel(event.date))
                ) {
                  note = NoteSelection(original: SecurityNoteReference(index: index, event: event))
                }
              }
            }.font(.subheadline)
          }
        }
      }.padding(14)
    }
    .sheet(isPresented: $splitting) {
      StockSplitSheet(security: security, model: model)
    }
    .sheet(item: $note) { selection in
      SecurityNoteSheet(
        security: security, original: selection.original, model: model)
    }
  }

  @ViewBuilder private var dividendAction: some View {
    if canRequestDividendEvents(for: security) {
      if model.configuredQuoteProviders.contains(QuoteAPIProvider.divvyDiary.rawValue) {
        Button {
          model.updateDividends(securityIds: [security.id])
        } label: {
          Label(L10n.text("Fetch dividends"), systemImage: "arrow.clockwise")
        }.disabled(model.dividendUpdating)
          .help(L10n.text("Fetches distribution dates and amounts per share from DivvyDiary."))
      } else {
        Button(L10n.text("Add DivvyDiary key …")) { model.selection = .settings }
      }
    }
  }

  private func dividendTable(_ rows: [DividendEventRow]) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(L10n.text("Distributions")).font(.subheadline.weight(.semibold)).accessibilityAddTraits(
        .isHeader)
      SortableTable(rows) { sort in
        TableColumn(L10n.text("Ex-date"), sortUsing: sort.text("exDate", { $0.exDate })) { row in
          dateCell(row.exDate)
        }.width(
          min: 76, ideal: 102)
        TableColumn(
          L10n.text("Payment date"), sortUsing: sort.text("paymentDate", { $0.paymentDate })
        ) { row in dateCell(row.paymentDate) }.width(
          min: 78, ideal: 102)
        TableColumn(L10n.text("Amount per share"), sortUsing: sort.decimal("amount", { $0.amount }))
        { row in
          FinancialValue(row.amountLabel).lineLimit(1).monospacedDigit()
            .help(hidesFinancialValues ? "" : row.amountLabel)
        }.width(min: 105, ideal: 135)
        TableColumn(L10n.text("Source"), sortUsing: sort.text("source", { $0.sourceLabel })) {
          row in
          VStack(alignment: .leading, spacing: 2) {
            Text(row.sourceLabel).lineLimit(1).help(row.source ?? row.sourceLabel)
            if !hidesFinancialValues, let details = row.details {
              Text(details).font(.caption2).foregroundStyle(.secondary).lineLimit(1).help(details)
            }
          }
        }.width(min: 95, ideal: 140)
      }.tableStyle(.inset(alternatesRowBackgrounds: true))
        .frame(height: tableHeight(rows.count, rowHeight: 32, maxHeight: 295))
    }
  }

  private func dateCell(_ day: String?) -> some View {
    Text(day.map(WorkbenchFormat.dayLabel) ?? L10n.text("Unknown", key: "report.unknown"))
      .monospacedDigit()
  }

  private func eventTitle(_ type: String) -> String {
    switch type {
    case "STOCK_SPLIT": L10n.text("Stock split")
    case "NOTE": L10n.text("Note")
    default: type
    }
  }

  package init(security: Security, model: FeatureModel) {
    self.security = security
    self.model = model
  }
}

package struct SecurityNoteSheet: View {
  package let security: Security
  package let original: SecurityNoteReference?
  @ObservedObject package var model: FeatureModel
  @Environment(\.dismiss) private var dismiss
  @State private var date: Date
  @State private var message: String
  @State private var error: String?
  @State private var deleting = false
  @State private var validation: Validation?

  private struct Validation: Identifiable {
    let id = UUID()
    let document: PortfolioDocument
    let stamp: DocumentStamp
    let description: String
  }

  package init(security: Security, original: SecurityNoteReference?, model: FeatureModel) {
    self.security = security
    self.original = original
    self.model = model
    _date = State(initialValue: WorkbenchFormat.day(original?.event.date) ?? Date())
    _message = State(initialValue: original?.event.details ?? "")
  }

  package var body: some View {
    let request = validation
    SheetLayout(
      title: original == nil
        ? L10n.text("Add security note") : L10n.text("Edit security note"),
      subtitle: security.name, error: error, actionTitle: L10n.text("Save"),
      cancel: { dismiss() },
      submit: {
        validate(
          .save(date: WorkbenchFormat.iso(date), message: message), "Wertpapiernotiz gespeichert")
      },
      submitting: request != nil
    ) {
      DatePicker(L10n.text("Date"), selection: $date, displayedComponents: .date)
      TextField(L10n.text("Note"), text: $message, axis: .vertical).lineLimit(3...8)
      if original != nil {
        Button(L10n.text("Delete note …"), role: .destructive) { deleting = true }
      }
    }
    .confirmationDialog(L10n.text("Delete security note?"), isPresented: $deleting) {
      Button(L10n.text("Delete"), role: .destructive) {
        validate(.remove, "Wertpapiernotiz gelöscht")
      }
      Button(L10n.text("Cancel"), role: .cancel) {}
    }
    .task(id: request?.id) { if let request { await commit(request) } }
  }

  private func validate(_ mutation: SecurityNoteMutation, _ description: String) {
    guard validation == nil else { return }
    var candidate = model.document
    do {
      try changeSecurityNote(mutation, securityId: security.id, original: original, in: &candidate)
      error = nil
      validation = Validation(
        document: candidate, stamp: DocumentStamp(model), description: description)
    } catch { self.error = error.localizedDescription }
  }

  private func commit(_ request: Validation) async {
    let candidate = request.document
    do {
      try await calculateReport { try validatePortfolioXMLMutation(candidate) }
      guard request.stamp == DocumentStamp(model) else {
        throw ViewInputError(
          L10n.text("The portfolio changed. Review the note again."))
      }
      if await model.saveDocumentInBackground(candidate, description: request.description, expected: request.stamp) {
        dismiss()
      } else {
        error = model.error
        model.error = nil
      }
    } catch {
      guard !Task.isCancelled else { return }
      self.error = error.localizedDescription
    }
    if validation?.id == request.id { validation = nil }
  }
}

package struct StockSplitSheet: View {
  package let security: Security
  @ObservedObject package var model: FeatureModel
  @Environment(\.dismiss) private var dismiss
  @State private var input = SplitInput()
  @State private var preview: StockSplitPreview?
  @State private var document: DocumentStamp?
  @State private var error: String?

  private struct SplitInput: Equatable {
    var date = Date()
    var newShares = ""
    var oldShares = ""
    var transactions = true
    var quotes = true
  }

  package var body: some View {
    SheetLayout(
      title: L10n.text("Record stock split"), subtitle: security.name, error: error,
      actionTitle: L10n.text("Apply split"), cancel: { dismiss() }, submit: save
    ) {
      DatePicker(L10n.text("Valuation date"), selection: $input.date, displayedComponents: .date)
      TextField(L10n.text("New number of shares"), text: $input.newShares)
      TextField(L10n.text("Old number of shares"), text: $input.oldShares)
      Toggle(
        L10n.text("Adjust share quantities in earlier transactions"), isOn: $input.transactions)
      Toggle(L10n.text("Adjust historical quotes"), isOn: $input.quotes)
      Text(L10n.text("Select only data that still reflects the pre-split share count.")).font(
        .caption
      )
      .foregroundStyle(.secondary)
      Button(L10n.text("Check impact"), action: check)
      if let preview {
        Text(
          L10n.text(
            "Transactions to adjust: %@ · Historical quotes to adjust: %@",
            String(preview.changedTransactions), String(preview.changedPrices))
        )
        .font(.subheadline.monospacedDigit())
      }
    }.onChange(of: input) { _, _ in
      preview = nil
      error = nil
    }
  }

  private func check() {
    preview = nil
    error = nil
    do {
      let new = try WorkbenchFormat.localizedDecimal(
        input.newShares, label: L10n.text("New number of shares"))
      let old = try WorkbenchFormat.localizedDecimal(
        input.oldShares, label: L10n.text("Old number of shares"))
      preview = try previewStockSplit(
        model.document, securityId: security.id, exDate: WorkbenchFormat.iso(input.date),
        newShares: new, oldShares: old, changeTransactions: input.transactions,
        changeHistoricalQuotes: input.quotes)
      document = DocumentStamp(model)
    } catch let failure { error = failure.localizedDescription }
  }

  private func save() {
    guard let preview, let document else {
      error = L10n.text("Check the impact first.")
      return
    }
    guard document == DocumentStamp(model) else {
      error = L10n.text("The portfolio changed. Check the impact again.")
      return
    }
    Task {
      if await model.saveDocumentInBackground(preview.document, description: "Aktiensplit erfasst", expected: document) {
        dismiss()
      } else {
        error = model.error
        model.error = nil
      }
    }
  }

  package init(security: Security, model: FeatureModel) {
    self.security = security
    self.model = model
  }
}
