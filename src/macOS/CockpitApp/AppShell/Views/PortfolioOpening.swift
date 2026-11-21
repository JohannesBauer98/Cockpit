import AppContracts
import DesignSystem
import SwiftUI

extension View {
  /// Keep the current workbench or file chooser mounted until the open succeeds.
  func portfolioOpening(_ opening: Bool) -> some View {
    self
      .disabled(opening)
      .allowsHitTesting(!opening)
      .accessibilityHidden(opening)
      .overlay {
        if opening {
          VStack(spacing: 12) {
            ProgressView().controlSize(.large).accessibilityHidden(true)
            Text(L10n.text("Opening portfolio…")).font(.headline)
            Text(L10n.text("Cockpit is reading the file."))
              .font(.subheadline).foregroundStyle(.secondary)
          }
          .multilineTextAlignment(.center)
          .padding(24)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(WorkbenchStyle.background)
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier("portfolio.opening")
        }
      }
  }
}
