import Foundation
import PortfolioCore
import SwiftUI

struct SecurityEventsPanel: View {
  let security: Security
  @ObservedObject var model: AppModel
  @State private var splitting = false

  var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(
          title: "Wertpapierereignisse",
          subtitle: "Aktiensplits und aus Portfolio Performance übernommene Ereignisse"
        ) {
          Button {
            splitting = true
          } label: {
            Label("Aktiensplit erfassen", systemImage: "arrow.branch")
          }
        }
        let events = (security.events ?? []).sorted { $0.date > $1.date }
        if events.isEmpty {
          Text("Für dieses Wertpapier sind keine Ereignisse erfasst.").font(.subheadline)
            .foregroundStyle(.secondary)
        } else {
          ForEach(Array(events.enumerated()), id: \.offset) { _, event in
            Divider()
            HStack(alignment: .firstTextBaseline, spacing: 10) {
              Text(WorkbenchFormat.dayLabel(event.date)).monospacedDigit().frame(
                width: 88, alignment: .leading)
              VStack(alignment: .leading, spacing: 3) {
                Text(eventTitle(event.type)).fontWeight(.medium)
                if let details = event.details, !details.isEmpty {
                  Text(details).foregroundStyle(.secondary)
                }
              }
              Spacer()
              if let amount = event.amount {
                Text(WorkbenchFormat.money(amount, event.currency ?? security.currency))
                  .monospacedDigit()
              }
            }.font(.subheadline)
          }
        }
      }.padding(14)
    }.sheet(isPresented: $splitting) { StockSplitSheet(security: security, model: model) }
  }

  private func eventTitle(_ type: String) -> String {
    switch type {
    case "STOCK_SPLIT": "Aktiensplit"
    case "DIVIDEND_PAYMENT": "Dividendenzahlung"
    case "NOTE": "Notiz"
    default: type
    }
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
