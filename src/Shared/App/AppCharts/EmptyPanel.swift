import SwiftUI

package struct EmptyPanel<Actions: View>: View {
  package let title: String
  package let message: String
  package let symbol: String
  @ViewBuilder package var actions: () -> Actions

  package var body: some View {
    VStack(spacing: 9) {
      Image(systemName: symbol)
        .font(.title2.weight(.medium))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .foregroundStyle(WorkbenchStyle.teal)
        .frame(width: 46, height: 46)
        .background(WorkbenchStyle.teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
      Text(title).font(.headline)
      Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        .frame(maxWidth: 370)
      actions().padding(.top, 2)
    }
    .padding(22)
    .frame(maxWidth: .infinity, minHeight: 154)
  }

  package init(
    title: String, message: String, symbol: String, @ViewBuilder actions: @escaping () -> Actions
  ) {
    self.title = title
    self.message = message
    self.symbol = symbol
    self.actions = actions
  }
}

extension EmptyPanel where Actions == EmptyView {
  package init(_ title: String, _ message: String, symbol: String = "tray") {
    self.init(title: title, message: message, symbol: symbol) { EmptyView() }
  }
}
