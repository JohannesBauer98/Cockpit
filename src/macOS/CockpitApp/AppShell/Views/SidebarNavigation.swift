import AppContracts
import DesktopComponents
import SwiftUI

private struct CustomizeSidebarKey: FocusedValueKey {
  typealias Value = () -> Void
}

extension FocusedValues {
  var customizeSidebar: (() -> Void)? {
    get { self[CustomizeSidebarKey.self] }
    set { self[CustomizeSidebarKey.self] = newValue }
  }
}

struct SidebarNavigation: View {
  @Binding var selection: AppSection
  let layout: SidebarLayout
  let expand: (String, Bool) -> Void
  let customize: () -> Void

  var body: some View {
    VStack(spacing: 0) {
      navigationList
      footer
    }
  }

  private var navigationList: some View {
    List(selection: Binding<AppSection?>(
      get: { selection },
      set: { if let section = $0 { selection = section } }
    )) {
      ForEach(layout.groups) { group in
        let visible = group.sections.filter(layout.isVisible)
        if !visible.isEmpty {
          Section(isExpanded: Binding(
            get: { !layout.collapsed.contains(group.id) },
            set: { expand(group.id, $0) }
          )) {
            ForEach(visible) { section in
              Label(section.title, systemImage: section.icon)
                .tag(section)
                .guidanceTarget("section-" + section.rawValue)
            }
          } header: {
            Text(group.title)
          }
        }
      }
    }
    .listStyle(.sidebar)
    .guidanceTarget("navigation")
  }

  private var footer: some View {
    VStack(spacing: 2) {
      Divider()
        .padding(.horizontal, 5)
        .padding(.bottom, 3)
      SidebarFooterRow(
        title: AppSection.settings.title, symbol: AppSection.settings.icon,
        isSelected: selection == .settings
      ) {
        selection = .settings
      }
        .guidanceTarget("section-settings")
      SidebarFooterRow(
        title: L10n.text("Customize Sidebar"), symbol: "rectangle.leftthird.inset.filled",
        isSecondary: true, action: customize)
        .accessibilityIdentifier("sidebar-customize")
    }
    .padding(.horizontal, 10)
    .padding(.bottom, 8)
  }
}

struct SidebarFooterRow: View {
  let title: String
  let symbol: String
  var isSelected = false
  var isSecondary = false
  let action: () -> Void

  @State private var isHovered = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Image(systemName: symbol)
          .frame(width: 18)
          .foregroundStyle(isSecondary ? Color.secondary : WorkbenchStyle.teal)
          .accessibilityHidden(true)
        Text(title)
          .fontWeight(isSelected ? .semibold : .regular)
          .foregroundStyle(isSecondary ? Color.secondary : Color.primary)
      }
      .frame(maxWidth: .infinity, minHeight: 27, alignment: .leading)
      .padding(.horizontal, 6)
      .background(fill, in: RoundedRectangle(cornerRadius: 6))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  private var fill: Color {
    if isSelected { return WorkbenchStyle.teal.opacity(isHovered ? 0.24 : 0.18) }
    return isHovered ? Color.primary.opacity(0.06) : .clear
  }
}
