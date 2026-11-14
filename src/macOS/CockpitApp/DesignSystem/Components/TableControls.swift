import AppContracts
import SwiftUI

package struct SearchField: View {
  package let placeholder: String
  @Binding package var value: String
  package var maxWidth: CGFloat = 290
  package var body: some View {
    HStack(spacing: 5) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
      TextField(placeholder, text: $value).textFieldStyle(.plain)
      if !value.isEmpty {
        Button {
          value = ""
        } label: {
          Image(systemName: "xmark.circle.fill")
        }
        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(
          L10n.text("Clear search"))
      }
    }.padding(6).background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
      .frame(minWidth: 135, idealWidth: 220, maxWidth: maxWidth)
  }

  package init(placeholder: String, value: Binding<String>, maxWidth: CGFloat = 290) {
    self.placeholder = placeholder
    self._value = value
    self.maxWidth = maxWidth
  }
}

package struct EditButton: View {
  package let label: String
  package let action: () -> Void
  package var body: some View {
    Button(action: action) { Image(systemName: "pencil") }.buttonStyle(.borderless).help(label)
      .accessibilityLabel(label)
  }

  package init(label: String, action: @escaping () -> Void) {
    self.label = label
    self.action = action
  }
}

package func tableHeight(_ count: Int, rowHeight: CGFloat = 30, maxHeight: CGFloat = 490) -> CGFloat
{
  min(maxHeight, max(68, CGFloat(count) * rowHeight + 35))
}
