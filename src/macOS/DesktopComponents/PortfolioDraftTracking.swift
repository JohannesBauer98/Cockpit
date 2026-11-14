import DesignSystem
import AppContracts
import AppInterface
import SwiftUI

package struct PortfolioDraftTracking: ViewModifier {
  package let model: FeatureModel
  package let pending: Bool
  package let identity: UUID
  @State private var source = UUID()

  package func body(content: Content) -> some View {
    content
      .onChange(of: pending, initial: true) { _, value in
        model.setPendingImportDraft(value, source: source, for: identity)
      }
      .onDisappear {
        model.setPendingImportDraft(false, source: source, for: identity)
      }
  }

  package init(model: FeatureModel, pending: Bool, identity: UUID) {
    self.model = model
    self.pending = pending
    self.identity = identity
  }
}

extension View {
  package func trackPortfolioDraft(_ pending: Bool, in model: FeatureModel) -> some View {
    modifier(
      PortfolioDraftTracking(
        model: model, pending: pending, identity: model.documentIdentity))
  }
}
