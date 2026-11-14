import AppContracts
import AppInterface
import DesktopComponents
import PortfolioCore
import SwiftUI

package struct DeliveryReversalButton: View {
  @ObservedObject package var model: FeatureModel
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  package let row: PortfolioCore.Transaction
  @State private var pending: Pending?

  private struct Pending: Identifiable {
    let preview: DeliveryReversalPreview
    let stamp: DocumentStamp
    var id: String { preview.before.id }
  }

  package var body: some View {
    Button(L10n.text("Reverse Delivery"), systemImage: "arrow.left.arrow.right") {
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
        Text(L10n.text("Reverse Delivery")).font(.title2.weight(.semibold))
        Text("\(bookingLabel(preview.before.type)) → \(bookingLabel(preview.after.type))")
          .font(.headline)
        Text(
          L10n.text(
            "The existing transaction changes direction. Shares, gross amount, fees and taxes stay the same."
          )
        )
        .foregroundStyle(.secondary)
        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 7) {
          GridRow {
            Text(L10n.text("Previous Net Amount"))
            FinancialValue("\(preview.before.amount) \(currency)").monospacedDigit()
          }
          GridRow {
            Text(L10n.text("New Net Amount"))
            FinancialValue("\(preview.after.amount) \(currency)").monospacedDigit()
          }
          GridRow {
            Text(L10n.text("Gross Amount"))
            FinancialValue("\(preview.grossAmount) \(currency)").monospacedDigit()
          }
        }
        if !current {
          Text(L10n.text("The portfolio has changed. Reopen the preview.")).foregroundStyle(.orange)
        }
        HStack {
          Spacer()
          Button(L10n.text("Cancel")) { self.pending = nil }.keyboardShortcut(.cancelAction)
          Button(L10n.text("Change Direction")) {
            if model.commitDeliveryReversal(preview, expected: pending.stamp) {
              self.pending = nil
            }
          }.buttonStyle(.borderedProminent).disabled(!current || hidesFinancialValues)
            .accessibilityIdentifier("deliveryReversal.commit")
        }
      }.padding(22).frame(minWidth: 420)
    }
  }

  package init(model: FeatureModel, row: PortfolioCore.Transaction) {
    self.model = model
    self.row = row
  }
}
