import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import SwiftUI

struct SecurityEventsPanel: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  let security: Security
  @ObservedObject var model: AppModel
  @State private var splitting = false
  @State private var note: NoteSelection?

  private struct NoteSelection: Identifiable {
    let id = UUID()
    var original: SecurityNoteReference? = nil
  }

  var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(
          title: L10n.text("Wertpapierereignisse"),
          subtitle: L10n.text("Ausschüttungen, Notizen und Aktiensplits")
        ) {
          dividendAction
          Button {
            note = NoteSelection()
          } label: {
            Label(L10n.text("Notiz hinzufügen"), systemImage: "note.text.badge.plus")
          }
          Button {
            splitting = true
          } label: {
            Label(L10n.text("Aktiensplit erfassen"), systemImage: "arrow.branch")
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
          Text(L10n.text("Für dieses Wertpapier sind keine Ereignisse erfasst.")).font(.subheadline)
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
                  label: L10n.text("Notiz vom %@ bearbeiten", WorkbenchFormat.dayLabel(event.date))
                ) {
                  note = NoteSelection(original: SecurityNoteReference(index: index, event: event))
                }
              }
            }.font(.subheadline)
          }
        }
      }.padding(14)
    }
    .sheet(isPresented: $splitting) { StockSplitSheet(security: security, model: model) }
    .sheet(item: $note) { selection in
      SecurityNoteSheet(security: security, original: selection.original, model: model)
    }
  }

  @ViewBuilder private var dividendAction: some View {
    if canRequestDividendEvents(for: security) {
      if model.configuredQuoteProviders.contains(QuoteAPIProvider.divvyDiary.rawValue) {
        Button {
          model.updateDividends(securityIds: [security.id])
        } label: {
          Label(L10n.text("Dividenden abrufen"), systemImage: "arrow.clockwise")
        }.disabled(model.dividendUpdating)
          .help(L10n.text("Ruft Ausschüttungstermine und Beträge pro Anteil bei DivvyDiary ab."))
      } else {
        Button(L10n.text("DivvyDiary-Schlüssel hinterlegen …")) { model.selection = .settings }
      }
    }
  }

  private func dividendTable(_ rows: [DividendEventRow]) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(L10n.text("Ausschüttungen")).font(.subheadline.weight(.semibold)).accessibilityAddTraits(
        .isHeader)
      Table(rows) {
        TableColumn(L10n.text("Ex-Datum")) { row in dateCell(row.exDate) }.width(
          min: 76, ideal: 102)
        TableColumn(L10n.text("Zahlungstag")) { row in dateCell(row.paymentDate) }.width(
          min: 78, ideal: 102)
        TableColumn(L10n.text("Betrag pro Anteil")) { row in
          FinancialValue(row.amountLabel).lineLimit(1).monospacedDigit()
            .help(hidesFinancialValues ? "" : row.amountLabel)
        }.width(min: 105, ideal: 135)
        TableColumn(L10n.text("Quelle")) { row in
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
    Text(day.map(WorkbenchFormat.dayLabel) ?? L10n.text("Offen")).monospacedDigit()
  }

  private func eventTitle(_ type: String) -> String {
    switch type {
    case "STOCK_SPLIT": L10n.text("Aktiensplit")
    case "NOTE": L10n.text("Notiz")
    default: type
    }
  }
}

private struct SecurityNoteSheet: View {
  let security: Security
  let original: SecurityNoteReference?
  @ObservedObject var model: AppModel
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

  init(security: Security, original: SecurityNoteReference?, model: AppModel) {
    self.security = security
    self.original = original
    self.model = model
    _date = State(initialValue: WorkbenchFormat.day(original?.event.date) ?? Date())
    _message = State(initialValue: original?.event.details ?? "")
  }

  var body: some View {
    let request = validation
    SheetLayout(
      title: original == nil
        ? L10n.text("Wertpapiernotiz hinzufügen") : L10n.text("Wertpapiernotiz bearbeiten"),
      subtitle: security.name, error: error, actionTitle: L10n.text("Speichern"),
      cancel: { dismiss() },
      submit: {
        validate(
          .save(date: WorkbenchFormat.iso(date), message: message), "Wertpapiernotiz gespeichert")
      },
      submitting: request != nil
    ) {
      DatePicker(L10n.text("Datum"), selection: $date, displayedComponents: .date)
      TextField(L10n.text("Notiz"), text: $message, axis: .vertical).lineLimit(3...8)
      if original != nil {
        Button(L10n.text("Notiz löschen …"), role: .destructive) { deleting = true }
      }
    }
    .confirmationDialog(L10n.text("Wertpapiernotiz löschen?"), isPresented: $deleting) {
      Button(L10n.text("Löschen"), role: .destructive) {
        validate(.remove, "Wertpapiernotiz gelöscht")
      }
      Button(L10n.text("Abbrechen"), role: .cancel) {}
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
          L10n.text("Das Portfolio wurde inzwischen geändert. Prüfe die Notiz erneut."))
      }
      if model.saveDocument(candidate, description: request.description) {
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

private struct StockSplitSheet: View {
  let security: Security
  @ObservedObject var model: AppModel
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

  var body: some View {
    SheetLayout(
      title: L10n.text("Aktiensplit erfassen"), subtitle: security.name, error: error,
      actionTitle: L10n.text("Split übernehmen"), cancel: { dismiss() }, submit: save
    ) {
      DatePicker(L10n.text("Stichtag"), selection: $input.date, displayedComponents: .date)
      TextField(L10n.text("Neue Stückzahl"), text: $input.newShares)
      TextField(L10n.text("Alte Stückzahl"), text: $input.oldShares)
      Toggle(L10n.text("Stückzahlen früherer Buchungen anpassen"), isOn: $input.transactions)
      Toggle(L10n.text("Historische Kurse anpassen"), isOn: $input.quotes)
      Text(L10n.text("Wähle nur Daten aus, die noch auf der alten Stückelung beruhen.")).font(
        .caption
      )
      .foregroundStyle(.secondary)
      Button(L10n.text("Auswirkungen prüfen"), action: check)
      if let preview {
        Text(
          L10n.text(
            "%@ Buchungen · %@ historische Kurse werden angepasst.",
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
        input.newShares, label: L10n.text("Neue Stückzahl"))
      let old = try WorkbenchFormat.localizedDecimal(
        input.oldShares, label: L10n.text("Alte Stückzahl"))
      preview = try previewStockSplit(
        model.document, securityId: security.id, exDate: WorkbenchFormat.iso(input.date),
        newShares: new, oldShares: old, changeTransactions: input.transactions,
        changeHistoricalQuotes: input.quotes)
      document = DocumentStamp(model)
    } catch let failure { error = failure.localizedDescription }
  }

  private func save() {
    guard let preview, let document else {
      error = L10n.text("Prüfe zuerst die Auswirkungen.")
      return
    }
    guard document == DocumentStamp(model) else {
      error = L10n.text("Das Portfolio wurde geändert. Prüfe die Auswirkungen erneut.")
      return
    }
    if model.saveDocument(preview.document, description: "Aktiensplit erfasst") {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}
