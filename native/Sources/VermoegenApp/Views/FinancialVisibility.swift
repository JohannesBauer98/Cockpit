import SwiftUI

enum FinancialVisibility {
  static let placeholder = "••••"
  static let hiddenLabel = L10n.text("Werte ausgeblendet")

  static func display(_ value: String, hidden: Bool) -> String {
    hidden ? placeholder : value
  }
}

private struct FinancialVisibilityKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  var hidesFinancialValues: Bool {
    get { self[FinancialVisibilityKey.self] }
    set { self[FinancialVisibilityKey.self] = newValue }
  }
}

struct FinancialValue: View {
  let value: String
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues

  init(_ value: String) { self.value = value }

  var body: some View {
    if hidesFinancialValues {
      Text(FinancialVisibility.placeholder)
        .foregroundStyle(.secondary)
        .accessibilityLabel(L10n.text("Wert ausgeblendet"))
    } else {
      Text(value)
    }
  }
}

struct FinancialPrivacyNotice: View {
  var minHeight: CGFloat = 120

  var body: some View {
    Label(FinancialVisibility.hiddenLabel, systemImage: "eye.slash")
      .font(.subheadline)
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity, minHeight: minHeight)
  }
}

// Chart axes, geometry, colors and accessibility elements can all reveal values.
struct FinancialContent<Content: View>: View {
  var minHeight: CGFloat = 120
  @ViewBuilder var content: () -> Content
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues

  var body: some View {
    if hidesFinancialValues {
      FinancialPrivacyNotice(minHeight: minHeight)
    } else {
      content()
    }
  }
}

// Keep a dismissal action available when a value-bearing preview is already open.
struct FinancialPreview<Content: View>: View {
  @ViewBuilder var content: () -> Content
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    if hidesFinancialValues {
      VStack(spacing: 0) {
        FinancialPrivacyNotice()
        Button(L10n.text("Schließen"), role: .cancel) { dismiss() }
          .keyboardShortcut(.cancelAction)
      }
      .padding(16)
      .frame(minWidth: 320)
    } else {
      content()
    }
  }
}
