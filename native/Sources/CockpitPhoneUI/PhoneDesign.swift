import AppContracts
import AppPresentation
import SwiftUI

enum PhoneTheme {
  static let ink = Color(red: 0.06, green: 0.23, blue: 0.21)
  static let mint = Color(red: 0.65, green: 0.87, blue: 0.77)

  static func accent(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? mint : Color(red: 0.13, green: 0.45, blue: 0.40)
  }

  static func surface(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Color(white: 0.15) : .white
  }
  static func canvas(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Color(white: 0.09) : Color(red: 0.95, green: 0.96, blue: 0.94)
  }
}

struct PhoneCard<Content: View>: View {
  @Environment(\.colorScheme) private var scheme
  let content: Content
  init(@ViewBuilder content: () -> Content) { self.content = content() }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) { content }
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(PhoneTheme.surface(scheme), in: RoundedRectangle(cornerRadius: 18))
      .overlay {
        RoundedRectangle(cornerRadius: 18).strokeBorder(Color.primary.opacity(0.075))
      }
  }
}

struct PhoneSection<Content: View>: View {
  let title: String
  let content: Content
  init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.headline).accessibilityAddTraits(.isHeader)
      content
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct PhoneRow: View {
  @Environment(\.colorScheme) private var scheme
  let title: String
  var detail: String? = nil
  var symbol: String? = nil
  var value: String? = nil
  var sensitive = true
  var next = false

  var body: some View {
    HStack(spacing: 10) {
      if let symbol {
        Image(systemName: symbol)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(PhoneTheme.accent(scheme))
          .frame(width: 34, height: 34)
          .background(PhoneTheme.accent(scheme).opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
          .accessibilityHidden(true)
      }
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.subheadline.weight(.semibold))
        if let detail {
          Text(detail).font(.caption).foregroundStyle(.secondary)
        }
      }
      Spacer(minLength: 5)
      if let value {
        Group {
          if sensitive { FinancialValue(value) }
          else { Text(value) }
        }.font(.subheadline.weight(.medium)).monospacedDigit()
      }
      if next {
        Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
          .foregroundStyle(.secondary).accessibilityHidden(true)
      }
    }
    .padding(.horizontal, 13)
    .padding(.vertical, 10)
    .frame(minHeight: 48)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }
}

struct PhoneEmpty: View {
  @Environment(\.colorScheme) private var scheme
  let title: String
  let symbol: String
  var detail: String? = nil

  var body: some View {
    PhoneCard {
      VStack(spacing: 9) {
        Image(systemName: symbol).font(.title2).foregroundStyle(PhoneTheme.accent(scheme))
          .accessibilityHidden(true)
        Text(title).font(.subheadline.weight(.semibold))
        if let detail {
          Text(detail).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
      }.frame(maxWidth: .infinity).padding(22)
    }
  }
}

struct PhoneSelectionMenu<Options: View>: View {
  let title: String
  let selection: String
  @ViewBuilder let options: () -> Options

  var body: some View {
    Menu(content: options) {
      HStack(spacing: 12) {
        Text(selection).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
          .accessibilityHidden(true)
      }
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .contentShape(Rectangle())
    }
    .accessibilityLabel(title)
    .accessibilityValue(selection)
  }
}

struct PhoneMetric: View {
  let title: String
  let value: String
  var sensitive = true

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.caption).foregroundStyle(.secondary)
      Group {
        if sensitive { FinancialValue(value) }
        else { Text(value) }
      }.font(.title3.weight(.semibold)).monospacedDigit()
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct PhoneMetricPair: View {
  let first: PhoneMetric
  let second: PhoneMetric
  var body: some View {
    PhoneCard {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 12) { first; Divider(); second }.fixedSize(horizontal: false, vertical: true)
        VStack(alignment: .leading, spacing: 12) { first; Divider(); second }
      }.padding(14)
    }
  }
}

struct PhoneAction: View {
  let title: String
  let symbol: String
  var prominent = true
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Label(title, systemImage: symbol)
        .font(.subheadline.weight(.semibold))
        .frame(maxWidth: .infinity, minHeight: 33)
    }
    .buttonStyle(PhoneButtonStyle(prominent: prominent))
  }
}

private struct PhoneButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  let prominent: Bool
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.padding(.horizontal, 12).padding(.vertical, 8)
      .foregroundStyle(prominent ? Color.white : Color.primary)
      .background(
        prominent ? PhoneTheme.ink : Color.primary.opacity(0.06),
        in: RoundedRectangle(cornerRadius: 13))
      .opacity(!enabled ? 0.42 : configuration.isPressed ? 0.72 : 1)
  }
}

struct PhoneField: View {
  let label: String
  @Binding var value: String
  var decimal = false
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
      TextField(label, text: $value)
        .textFieldStyle(.plain)
        #if os(iOS)
        .keyboardType(decimal ? .decimalPad : .default)
        #endif
        .padding(10)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
    }
  }
}

extension AppSection {
  var phoneTitle: String {
    switch self {
    case .performance: L10n.text("Performance")
    case .dashboards: L10n.text("Dashboards")
    case .transfer: L10n.text("Import & Export")
    default: title
    }
  }
}
