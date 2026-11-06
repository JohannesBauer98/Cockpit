import AppKit
import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI
import UniformTypeIdentifiers

struct TradeRepublicCorrectionAction: View {
  @ObservedObject var model: AppModel
  let accountId: String
  @State private var correction: Correction?
  @State private var isReading = false

  private struct Correction: Identifiable {
    let id = UUID()
    let session: EditorSession
    let preview: TradeRepublicDividendCorrectionPreview
    let filename: String
  }

  var body: some View {
    Button("TR-Dividendenkorrektur prüfen …", action: choose)
      .disabled(accountId.isEmpty || isReading)
      .help("Ordnet einen Storno oder eine Reklassifizierung einer vorhandenen Dividende zu.")
      .sheet(item: $correction) { value in
        let original = value.preview.original
        let replacement = value.preview.replacement
        SheetLayout(
          title: replacement == nil ? "Dividendenstorno prüfen" : "Reklassifizierung prüfen",
          subtitle: value.filename, error: model.error,
          actionTitle: replacement == nil ? "Ursprüngliche Dividende entfernen" : "Beträge ersetzen",
          cancel: { correction = nil },
          submit: { commit(value) }
        ) {
          Section("Vorhandene Buchung") {
            LabeledContent("Wertpapier", value: value.preview.isin)
            LabeledContent("Buchungstag", value: WorkbenchFormat.dayLabel(original.date))
            if let exDate = original.exDate {
              LabeledContent("Ex-Tag", value: WorkbenchFormat.dayLabel(exDate))
            }
            LabeledContent("Nettobetrag", value: WorkbenchFormat.money(original.amount, original.currency))
            breakdown(original.units)
          }
          Section("Korrektur") {
            LabeledContent("Wertstellung", value: WorkbenchFormat.dayLabel(value.preview.bookingDate))
            if let replacement {
              LabeledContent("Korrigiertes Netto",
                value: WorkbenchFormat.money(replacement.amount, replacement.currency))
              breakdown(replacement.units)
              Text("Die vorhandene Dividende behält ihr ursprüngliches Buchungsdatum.")
            } else {
              Text("Das Storno entspricht den Beträgen der vorhandenen Dividende. Beim Bestätigen wird diese Buchung entfernt.")
            }
            Text("Vergleiche die Zuordnung mit der Originalabrechnung und dem Kontoauszug.")
          }
        }
      }
  }

  private func breakdown(_ units: [TransactionUnit]) -> some View {
    ForEach(Array(units.enumerated()), id: \.offset) { _, unit in
      let title = switch unit.type {
      case "GROSS_VALUE": "Bruttobetrag"
      case "TAX": "Steuer"
      case "FEE": "Gebühr"
      default: unit.type
      }
      let amount = WorkbenchFormat.money(unit.amount, unit.currency)
      if let currency = unit.forexCurrency, let foreign = unit.forexAmount {
        LabeledContent(title, value: amount + " · " + WorkbenchFormat.money(foreign, currency))
      } else {
        LabeledContent(title, value: amount)
      }
    }
  }

  private func choose() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.pdf]
    let session = EditorSession(document: DocumentStamp(model))
    let target = accountId
    let document = model.document
    guard panel.runModal() == .OK, let url = panel.url else { return }

    model.error = nil
    isReading = true
    Task {
      let worker = Task.detached(priority: .userInitiated) {
        try previewTradeRepublicDividendCorrection(
          PDFImportLoader.loadText(url), in: document, accountId: target)
      }
      defer { isReading = false }
      do {
        guard let preview = try await worker.value else {
          model.error = "Die PDF-Datei ist kein unterstützter Trade-Republic-Dividendenkorrekturbeleg."
          return
        }
        guard session.document == DocumentStamp(model), target == accountId else {
          model.error = "Portfolio oder Verrechnungskonto wurden geändert. Wähle den Beleg erneut aus."
          return
        }
        correction = Correction(session: session, preview: preview, filename: url.lastPathComponent)
      } catch {
        guard session.document == DocumentStamp(model) else { return }
        model.error = error.localizedDescription
      }
    }
  }

  private func commit(_ value: Correction) {
    guard value.preview.original.ownerId == accountId else {
      model.error = "Das Verrechnungskonto wurde geändert. Wähle den Beleg erneut aus."
      return
    }
    guard value.session.commit(in: model, {
      model.updateDocument("Trade-Republic-Dividende korrigiert") {
        $0 = try applyTradeRepublicDividendCorrection(value.preview, to: $0)
      }
    }) else { return }
    correction = nil
  }
}
