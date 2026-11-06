import SwiftUI

private struct PortfolioDraftTracking: ViewModifier {
  let model: AppModel
  let pending: Bool
  let identity: UUID
  @State private var source = UUID()

  func body(content: Content) -> some View {
    content
      .onChange(of: pending, initial: true) { _, value in
        model.setPendingImportDraft(value, source: source, for: identity)
      }
      .onDisappear {
        model.setPendingImportDraft(false, source: source, for: identity)
      }
  }
}

extension View {
  func trackPortfolioDraft(_ pending: Bool, in model: AppModel) -> some View {
    modifier(PortfolioDraftTracking(model: model, pending: pending, identity: model.documentIdentity))
  }
}
