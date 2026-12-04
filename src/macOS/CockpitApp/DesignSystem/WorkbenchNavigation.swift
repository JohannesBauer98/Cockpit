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
      Label(title, systemImage: "chevron.backward")
        .font(.subheadline.weight(.medium))
        .foregroundStyle(WorkbenchStyle.teal)
        .padding(.horizontal, 12).frame(minHeight: 28)
        .cockpitGlass(in: Capsule(), interactive: true, fallback: .regularMaterial)
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
  }
}
