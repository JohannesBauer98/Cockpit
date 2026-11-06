import PortfolioCore
import SwiftUI

struct SecurityBookingMenu: View {
  let security: Security
  @ObservedObject var model: AppModel
  let edit: (NativeEditor) -> Void

  private var types: [String] {
    let depot = model.document.portfolios.isEmpty ? [] : ["DELIVERY_INBOUND", "DELIVERY_OUTBOUND"]
    guard !model.document.accounts.isEmpty else { return depot }
    return (depot.isEmpty ? [] : ["BUY", "SELL"]) + ["DIVIDENDS"] + depot
  }

  var body: some View {
    if !types.isEmpty {
      Menu {
        ForEach(types, id: \.self) { type in
          Button(bookingLabel(type) + " …") {
            let context = securityBookingContext(
              security, type: type, scope: model.reportScopeSelection, document: model.document)
            edit(.transaction(nil, context: context))
          }
        }
      } label: {
        Label(L10n.text("Record Transaction"), systemImage: "plus")
      }
    }
  }
}
