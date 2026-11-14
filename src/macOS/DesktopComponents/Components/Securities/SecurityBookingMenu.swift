import DesignSystem
import AppContracts
import AppInterface
import AppPresentation
import PortfolioCore
import SwiftUI

package struct SecurityBookingMenu: View {
  package let security: Security
  @ObservedObject package var model: FeatureModel
  package let edit: (NativeEditor) -> Void

  package var body: some View {
    let types = securityBookingTypes(in: model.document)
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
      }.fixedSize()
    }
  }

  package init(security: Security, model: FeatureModel, edit: @escaping (NativeEditor) -> Void) {
    self.security = security
    self.model = model
    self.edit = edit
  }
}
