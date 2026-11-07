import AppContracts
import AppInterface
import PortfolioCore
import SwiftUI

package struct SecurityBookingMenu: View {
  package let security: Security
  @ObservedObject package var model: FeatureModel
  package let edit: (NativeEditor) -> Void

  private var types: [String] {
    let depot = model.document.portfolios.isEmpty ? [] : ["DELIVERY_INBOUND", "DELIVERY_OUTBOUND"]
    guard !model.document.accounts.isEmpty else { return depot }
    return (depot.isEmpty ? [] : ["BUY", "SELL"]) + ["DIVIDENDS"] + depot
  }

  package var body: some View {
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

  package init(security: Security, model: FeatureModel, edit: @escaping (NativeEditor) -> Void) {
    self.security = security
    self.model = model
    self.edit = edit
  }
}
