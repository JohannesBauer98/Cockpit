import SwiftUI

extension Picker {
  /// Use the full localized segment labels when they fit and the same choices in a menu otherwise.
  package func workbenchPagePicker() -> some View {
    ViewThatFits(in: .horizontal) {
      self.pickerStyle(.segmented).fixedSize()
      self.pickerStyle(.menu)
    }
    .labelsHidden()
  }
}

package struct WorkbenchBackButton: View {
  private let title: String
  private let action: () -> Void

  package init(_ title: String, action: @escaping () -> Void) {
    self.title = title
    self.action = action
  }

  package var body: some View {
    Button(action: action) {
      Label {
        Text(title).foregroundStyle(Color.primary)
      } icon: {
        Image(systemName: "chevron.backward").foregroundStyle(WorkbenchStyle.teal)
      }
      .font(.subheadline.weight(.semibold))
      .padding(.horizontal, 12)
      .frame(minHeight: 28)
      .background {
        Color.clear
          .cockpitGlass(in: Capsule(), fallback: WorkbenchStyle.panel)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
  }
}
