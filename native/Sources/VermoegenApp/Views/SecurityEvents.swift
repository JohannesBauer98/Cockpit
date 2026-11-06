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
          title: "Wertpapierereignisse",
          subtitle: "Ausschüttungen, Notizen und Aktiensplits"
        ) {
          dividendAction
          Button {
            note = NoteSelection()
          } label: {
            Label("Notiz hinzufügen", systemImage: "note.text.badge.plus")
          }
          Button {
            splitting = true
          } label: {
            Label("Aktiensplit erfassen", systemImage: "arrow.branch")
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
          Text("Für dieses Wertpapier sind keine Ereignisse erfasst.").font(.subheadline)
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
                EditButton(label: "Notiz vom \(WorkbenchFormat.dayLabel(event.date)) bearbeiten") {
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
          Label("Dividenden abrufen", systemImage: "arrow.clockwise")
        }.disabled(model.dividendUpdating)
          .help("Ruft Ausschüttungstermine und Beträge pro Anteil bei DivvyDiary ab.")
      } else {
        Button("DivvyDiary-Schlüssel hinterlegen …") { model.selection = .settings }
      }
    }
  }

  private func dividendTable(_ rows: [DividendEventRow]) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Ausschüttungen").font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
      Table(rows) {
        TableColumn("Ex-Datum") { row in dateCell(row.exDate) }.width(min: 76, ideal: 102)
        TableColumn("Zahlungstag") { row in dateCell(row.paymentDate) }.width(min: 78, ideal: 102)
        TableColumn("Betrag pro Anteil") { row in
          FinancialValue(row.amountLabel).lineLimit(1).monospacedDigit()
            .help(hidesFinancialValues ? "" : row.amountLabel)
        }.width(min: 105, ideal: 135)
        TableColumn("Quelle") { row in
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
    Text(day.map(WorkbenchFormat.dayLabel) ?? "Offen").monospacedDigit()
  }

  private func eventTitle(_ type: String) -> String {
    switch type {
    case "STOCK_SPLIT": "Aktiensplit"
    case "NOTE": "Notiz"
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
      title: original == nil ? "Wertpapiernotiz hinzufügen" : "Wertpapiernotiz bearbeiten",
      subtitle: security.name, error: error, actionTitle: "Speichern", cancel: { dismiss() },
      submit: {
        validate(
          .save(date: WorkbenchFormat.iso(date), message: message), "Wertpapiernotiz gespeichert")
      },
      submitting: request != nil
    ) {
      DatePicker("Datum", selection: $date, displayedComponents: .date)
      TextField("Notiz", text: $message, axis: .vertical).lineLimit(3...8)
      if original != nil { Button("Notiz löschen …", role: .destructive) { deleting = true } }
    }
    .confirmationDialog("Wertpapiernotiz löschen?", isPresented: $deleting) {
      Button("Löschen", role: .destructive) { validate(.remove, "Wertpapiernotiz gelöscht") }
      Button("Abbrechen", role: .cancel) {}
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
        throw ViewInputError("Das Portfolio wurde inzwischen geändert. Prüfe die Notiz erneut.")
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
      title: "Aktiensplit erfassen", subtitle: security.name, error: error,
      actionTitle: "Split übernehmen", cancel: { dismiss() }, submit: save
    ) {
      DatePicker("Stichtag", selection: $input.date, displayedComponents: .date)
      TextField("Neue Stückzahl", text: $input.newShares)
      TextField("Alte Stückzahl", text: $input.oldShares)
      Toggle("Stückzahlen früherer Buchungen anpassen", isOn: $input.transactions)
      Toggle("Historische Kurse anpassen", isOn: $input.quotes)
      Text("Wähle nur Daten aus, die noch auf der alten Stückelung beruhen.").font(.caption)
        .foregroundStyle(.secondary)
      Button("Auswirkungen prüfen", action: check)
      if let preview {
        Text(
          "\(preview.changedTransactions) Buchungen · \(preview.changedPrices) historische Kurse werden angepasst."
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
      let new = try WorkbenchFormat.localizedDecimal(input.newShares, label: "Neue Stückzahl")
      let old = try WorkbenchFormat.localizedDecimal(input.oldShares, label: "Alte Stückzahl")
      preview = try previewStockSplit(
        model.document, securityId: security.id, exDate: WorkbenchFormat.iso(input.date),
        newShares: new, oldShares: old, changeTransactions: input.transactions,
        changeHistoricalQuotes: input.quotes)
      document = DocumentStamp(model)
    } catch let failure { error = failure.localizedDescription }
  }

  private func save() {
    guard let preview, let document else {
      error = "Prüfe zuerst die Auswirkungen."
      return
    }
    guard document == DocumentStamp(model) else {
      error = "Das Portfolio wurde geändert. Prüfe die Auswirkungen erneut."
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
