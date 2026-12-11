import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import PortfolioIO
import SwiftUI

struct PhoneDeliveryReversal: Identifiable {
  let preview: DeliveryReversalPreview
  let stamp: DocumentStamp
  var id: String { preview.before.id }
}

struct PhoneDeliveryReversalReview: View {
  @State private var saving = false
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.hidesFinancialValues) private var hidden
  let request: PhoneDeliveryReversal
  let close: () -> Void

  var body: some View {
    let preview = request.preview
    let current = model.isReady && request.stamp == model.stamp
    let currency = preview.before.currency
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        Text(L10n.text("Reverse Delivery")).font(WorkbenchStyle.pageTitleFont).accessibilityAddTraits(.isHeader)
        Text("\(bookingLabel(preview.before.type)) → \(bookingLabel(preview.after.type))").font(.headline)
        Text(L10n.text("The existing transaction changes direction. Shares, gross amount, fees and taxes stay the same."))
          .font(.subheadline).foregroundStyle(.secondary)
        PhoneCard {
          PhoneRow(title: L10n.text("Previous Net Amount"),
            value: WorkbenchFormat.money(preview.before.amount, currency))
          Divider()
          PhoneRow(title: L10n.text("New Net Amount"),
            value: WorkbenchFormat.money(preview.after.amount, currency))
          Divider()
          PhoneRow(title: L10n.text("Gross Amount"),
            value: WorkbenchFormat.money(preview.grossAmount, currency))
        }
        if !current {
          Label(L10n.text("The portfolio has changed. Reopen the preview."), systemImage: "exclamationmark.triangle")
        }
        PhoneAction(title: L10n.text("Change Direction"), symbol: "arrow.left.arrow.right") {
          Task { await save() }
        }.disabled(!current || hidden).accessibilityIdentifier("phone.booking.apply-reversal")
        PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: close)
      }.padding(18)
    }.disabled(saving)
  }

  private func save() async {
    guard !saving, !hidden, model.session.requireCurrentDocument(request.stamp) else { return }
    saving = true
    defer { saving = false }
    if await model.session.saveEditorChangesInBackground("Lieferrichtung umgekehrt", { document in
      document = try applyDeliveryReversal(request.preview, to: document)
    }) { close() }
  }
}
