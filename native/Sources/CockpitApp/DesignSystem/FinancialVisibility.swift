import AppContracts
import AppInterface
import SwiftUI

package enum FinancialVisibility {
  package static let placeholder = "••••"
  package static let hiddenLabel = L10n.text("Values hidden")

  package static func display(_ value: String, hidden: Bool) -> String {
    hidden ? placeholder : value
  }
}

package struct FinancialVisibilityKey: EnvironmentKey {
  package static let defaultValue = false

  package init() {}
}

extension EnvironmentValues {
  package var hidesFinancialValues: Bool {
    get { self[FinancialVisibilityKey.self] }
    set { self[FinancialVisibilityKey.self] = newValue }
  }
}

package struct FinancialValue: View {
  package let value: String
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues

  package init(_ value: String) { self.value = value }

  package var body: some View {
    if hidesFinancialValues {
      Text(FinancialVisibility.placeholder)
        .foregroundStyle(.secondary)
        .accessibilityLabel(L10n.text("Value hidden"))
    } else {
      Text(value)
    }
  }
}

package struct FinancialPrivacyNotice: View {
  package var minHeight: CGFloat = 120

  package var body: some View {
    Label(FinancialVisibility.hiddenLabel, systemImage: "eye.slash")
      .font(.subheadline)
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity, minHeight: minHeight)
  }

  package init(minHeight: CGFloat = 120) {
    self.minHeight = minHeight
  }
}

// Chart axes, geometry, colors and accessibility elements can all reveal values.

package struct FinancialContent<Content: View>: View {
  package var minHeight: CGFloat = 120
  @ViewBuilder package var content: () -> Content
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues

  package var body: some View {
    if hidesFinancialValues {
      FinancialPrivacyNotice(minHeight: minHeight)
    } else {
      content()
    }
  }

  package init(minHeight: CGFloat = 120, @ViewBuilder content: @escaping () -> Content) {
    self.minHeight = minHeight
    self.content = content
  }
}

// Keep a dismissal action available when a value-bearing preview is already open.

package struct FinancialPreview<Content: View>: View {
  @ViewBuilder package var content: () -> Content
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @Environment(\.dismiss) private var dismiss

  package var body: some View {
    if hidesFinancialValues {
      VStack(spacing: 0) {
        FinancialPrivacyNotice()
        Button(L10n.text("Close"), role: .cancel) { dismiss() }
          .keyboardShortcut(.cancelAction)
      }
      .padding(16)
      .frame(minWidth: 320)
    } else {
      content()
    }
  }

  package init(@ViewBuilder content: @escaping () -> Content) {
    self.content = content
  }
}
