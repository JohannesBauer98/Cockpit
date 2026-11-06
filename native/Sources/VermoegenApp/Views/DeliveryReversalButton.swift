import PortfolioCore
import SwiftUI

struct DeliveryReversalButton: View {
  @ObservedObject var model: AppModel
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  let row: PortfolioCore.Transaction
  @State private var pending: Pending?

  private struct Pending: Identifiable {
    let preview: DeliveryReversalPreview
    let stamp: DocumentStamp
    var id: String { preview.before.id }
  }

  var body: some View {
    Button(L10n.text("Lieferung umkehren"), systemImage: "arrow.left.arrow.right") {
      do {
        guard model.databaseReady else { return }
        let preview = try previewDeliveryReversal(model.document, transactionId: row.id)
        pending = Pending(preview: preview, stamp: DocumentStamp(model))
      } catch {
        model.error = error.localizedDescription
      }
    }
    .accessibilityIdentifier("deliveryReversal.preview")
    .sheet(item: $pending) { pending in
      let preview = pending.preview
      let currency = preview.before.currency
      let current = model.databaseReady && pending.stamp == DocumentStamp(model)
      VStack(alignment: .leading, spacing: 14) {
        Text(L10n.text("Lieferung umkehren")).font(.title2.weight(.semibold))
        Text("\(bookingLabel(preview.before.type)) → \(bookingLabel(preview.after.type))")
          .font(.headline)
        Text(L10n.text("Die bestehende Buchung wechselt die Richtung. Stückzahl, Brutto, Gebühren und Steuern bleiben erhalten."))
          .foregroundStyle(.secondary)
        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 7) {
          GridRow {
            Text(L10n.text("Alter Nettobetrag"))
            FinancialValue("\(preview.before.amount) \(currency)").monospacedDigit()
          }
          GridRow {
            Text(L10n.text("Neuer Nettobetrag"))
            FinancialValue("\(preview.after.amount) \(currency)").monospacedDigit()
          }
          GridRow {
            Text(L10n.text("Bruttobetrag"))
            FinancialValue("\(preview.grossAmount) \(currency)").monospacedDigit()
          }
        }
        if !current {
          Text(L10n.text("Das Portfolio wurde geändert. Öffne die Vorschau erneut.")).foregroundStyle(.orange)
        }
        HStack {
          Spacer()
          Button(L10n.text("Abbrechen")) { self.pending = nil }.keyboardShortcut(.cancelAction)
          Button(L10n.text("Richtung ändern")) {
            if model.commitDeliveryReversal(preview, expected: pending.stamp) {
              self.pending = nil
            }
          }.buttonStyle(.borderedProminent).disabled(!current || hidesFinancialValues)
            .accessibilityIdentifier("deliveryReversal.commit")
        }
      }.padding(22).frame(minWidth: 420)
    }
  }
}
