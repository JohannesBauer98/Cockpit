import SwiftUI

/// Matching selection labels for workbench filters and inspector controls.
package struct SelectionFieldLabel: View {
  private let title: String
  private let symbol: String?
  private let active: Bool
  private let wraps: Bool

  package init(title: String, symbol: String? = nil, active: Bool = false, wraps: Bool = false) {
    self.title = title
    self.symbol = symbol
    self.active = active
    self.wraps = wraps
  }

  package var body: some View {
    HStack(spacing: 7) {
      if let symbol {
        Image(systemName: symbol).foregroundStyle(WorkbenchStyle.teal).accessibilityHidden(true)
      }
      Text(title)
        .lineLimit(wraps ? nil : 1)
        .fixedSize(horizontal: false, vertical: wraps)
      Spacer(minLength: 0)
      Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
        .foregroundStyle(.secondary).accessibilityHidden(true)
    }
    .padding(.horizontal, 9)
    #if os(iOS)
    .padding(.vertical, 3)
    .frame(minHeight: 36)
    #else
    .padding(.vertical, 4)
    .frame(minHeight: 30)
    #endif
    .background(active ? WorkbenchStyle.teal.opacity(0.12) : WorkbenchStyle.panel,
      in: RoundedRectangle(cornerRadius: 6))
    .overlay {
      RoundedRectangle(cornerRadius: 6)
        .strokeBorder(active ? WorkbenchStyle.teal.opacity(0.30) : WorkbenchStyle.panelBorder)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    #if os(iOS)
    .frame(minHeight: 44)
    #endif
    .contentShape(Rectangle())
  }
}
