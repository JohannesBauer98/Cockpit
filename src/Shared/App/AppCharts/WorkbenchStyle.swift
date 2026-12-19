import AppPresentation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

package enum WorkbenchStyle {
  // Both native styles start at 22 pt. Let the system handle scaling and spacing.
  #if os(macOS)
  package static let pageTitleFont = Font.title.bold()
  #else
  package static let pageTitleFont = Font.title2.bold()
  #endif

  #if os(macOS)
  package static let accent = Color(
    nsColor: NSColor(srgbRed: 0.12, green: 0.40, blue: 0.37, alpha: 1))
  #else
  package static let accent = Color(red: 0.12, green: 0.40, blue: 0.37)
  #endif
  package static let teal = adaptive(light: (0.12, 0.40, 0.37), dark: (0.43, 0.76, 0.69))
  package static let gold = adaptive(light: (0.50, 0.34, 0.17), dark: (0.87, 0.69, 0.43))
  package static let blue = adaptive(light: (0.26, 0.40, 0.65), dark: (0.55, 0.69, 0.92))
  package static let purple = adaptive(light: (0.49, 0.37, 0.59), dark: (0.75, 0.59, 0.85))
  package static let negative = adaptive(light: (0.70, 0.22, 0.24), dark: (1.0, 0.56, 0.55))
  package static let palette: [Color] = [teal, gold, blue, .mint, .indigo, .orange, .purple, .pink]
  package static let panel = adaptive(light: (1, 1, 1), dark: (0.135, 0.15, 0.16))
  package static let background = adaptive(light: (0.949, 0.957, 0.961), dark: (0.085, 0.099, 0.11))
  #if os(macOS)
  package static let panelBorder = Color(nsColor: .separatorColor)
  #else
  package static let panelBorder = Color(uiColor: .separator)
  #endif
  package static let panelCorner: CGFloat = 16
  package static let panelInset: CGFloat = 18
  package static let pageSpacing: CGFloat = 18

  package static func adaptive(
    light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)
  ) -> Color {
    #if os(macOS)
    Color(
      nsColor: NSColor(name: nil) { appearance in
        let components = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        return NSColor(
          srgbRed: components.0, green: components.1, blue: components.2, alpha: 1)
      })
    #else
    Color(uiColor: UIColor { traits in
      let components = traits.userInterfaceStyle == .dark ? dark : light
      return UIColor(red: components.0, green: components.1, blue: components.2, alpha: 1)
    })
    #endif
  }
}

extension WorkbenchFormat {
  package static func percentColor(_ value: Double?) -> Color {
    guard let value, value != 0 else { return .secondary }
    return value < 0 ? WorkbenchStyle.negative : WorkbenchStyle.teal
  }
}

/// Shared by the phone shell and chart sheets, including native toolbar items.
package struct DialogActionButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var enabled

  package init() {}

  package func makeBody(configuration: Configuration) -> some View {
    let label = configuration.label.font(.subheadline.weight(.semibold))
      .padding(.horizontal, 12)
      .frame(minHeight: 36)
    return Group {
      if configuration.role == .cancel {
        label.foregroundStyle(.primary)
          .cockpitGlass(in: Capsule(), interactive: enabled, fallback: .regularMaterial)
      } else {
        label.foregroundStyle(.white)
          .cockpitGlass(in: Capsule(), interactive: enabled, fallback: WorkbenchStyle.accent, tint: WorkbenchStyle.accent)
      }
    }
    .frame(minWidth: 44, minHeight: 44)
    .contentShape(Rectangle())
    .opacity(!enabled ? 0.42 : configuration.isPressed ? 0.72 : 1)
  }
}
