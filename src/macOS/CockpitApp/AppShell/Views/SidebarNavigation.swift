import AppContracts
import DesignSystem
import SwiftUI

private struct CustomizeSidebarKey: FocusedValueKey {
  typealias Value = () -> Void
}

private struct ToggleSidebarKey: FocusedValueKey {
  typealias Value = () -> Void
}

extension FocusedValues {
  var toggleSidebar: (() -> Void)? {
    get { self[ToggleSidebarKey.self] }
    set { self[ToggleSidebarKey.self] = newValue }
  }

  var customizeSidebar: (() -> Void)? {
    get { self[CustomizeSidebarKey.self] }
    set { self[CustomizeSidebarKey.self] = newValue }
  }
}

/// The whole header opens the workspace menu, including at the minimum sidebar width.
struct WorkspaceMenu: View {
  let workspace: SidebarWorkspace
  let select: (SidebarWorkspace) -> Void

  var body: some View {
    Menu {
      Picker(L10n.text("Switch workspace"), selection: Binding(get: { workspace }, set: select)) {
        ForEach([SidebarWorkspace.combined, .portfolio, .realEstate], id: \.self) { item in
          Label(item.title, systemImage: item.icon).tag(item)
        }
      }.pickerStyle(.inline)
    } label: {
      HStack(spacing: 8) {
        Image(systemName: workspace.icon)
          .font(.system(size: 16, weight: .semibold))
          .foregroundStyle(WorkbenchStyle.teal)
          .frame(width: 32, height: 32)
          .background(WorkbenchStyle.teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
        VStack(alignment: .leading, spacing: 2) {
          Text("Cockpit Portfolio").font(.headline)
          Text(workspace.title).font(.caption).foregroundStyle(.secondary)
        }.lineLimit(1)
        Spacer(minLength: 0)
        Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.medium))
          .foregroundStyle(.secondary)
      }
      .padding(.horizontal, 10).padding(.vertical, 8)
      .contentShape(Rectangle())
    }
    .menuStyle(.borderlessButton).menuIndicator(.hidden)
    .help(L10n.text("Switch workspace") + " · " + workspace.title)
    .accessibilityLabel(L10n.text("Switch workspace")).accessibilityValue(workspace.title)
  }
}

struct SidebarNavigation: View {
  @Binding var selection: SidebarDestination
  let workspace: SidebarWorkspace
  let layout: SidebarLayout
  let expand: (String, Bool) -> Void
  let customize: () -> Void
  @FocusState private var focusedSection: SidebarDestination?
  @State private var clickedSection: SidebarDestination?

  var body: some View {
    VStack(spacing: 0) {
      navigationList
      footer
    }
  }

  private var navigationList: some View {
    ScrollViewReader { scroll in
      ScrollView {
        VStack(alignment: .leading, spacing: 13) {
          ForEach(layout.groups) { group in
            let visible = group.destinations.filter(layout.isVisible)
            if !visible.isEmpty {
              DisclosureGroup(isExpanded: Binding(
                get: { !layout.collapsed.contains(group.id) },
                set: { expand(group.id, $0) }
              )) {
                VStack(spacing: 2) {
                  ForEach(visible) { section in
                    SidebarActionRow(title: navigationTitle(section), symbol: section.icon,
                      isSelected: selection == section) {
                        clickedSection = section
                        selection = section
                      }
                      .focusable()
                      .focusEffectDisabled()
                      .focused($focusedSection, equals: section)
                      .overlay {
                        if focusedSection == section && clickedSection != section {
                          RoundedRectangle(cornerRadius: 6).strokeBorder(WorkbenchStyle.teal, lineWidth: 1.5)
                            .allowsHitTesting(false).accessibilityHidden(true)
                        }
                      }
                      .onKeyPress(.upArrow) { moveFocus(by: -1); return .handled }
                      .onKeyPress(.downArrow) { moveFocus(by: 1); return .handled }
                      .onKeyPress(.return) { activateFromKeyboard(section); return .handled }
                      .onKeyPress(.space) { activateFromKeyboard(section); return .handled }
                      .guidanceTarget("section-" + section.id)
                      .id(section)
                  }
                }.padding(.top, 3)
              } label: {
                Text(group.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                  .lineLimit(1).truncationMode(.tail).help(group.title)
                  .accessibilityAddTraits(.isHeader)
              }
            }
          }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .topLeading)
      }
      .clipped()
      .defaultScrollAnchor(.top)
      .onChange(of: focusedSection) { previous, section in
        if clickedSection == previous, clickedSection != section { clickedSection = nil }
        if let section { scroll.scrollTo(section) }
      }
    }
    .guidanceTarget("navigation")
  }

  private func navigationTitle(_ section: SidebarDestination) -> String {
    workspace == .realEstate && section == .workspace(.combined) ? L10n.text("Back to total wealth") : section.title
  }

  private func moveFocus(by offset: Int) {
    let visible = layout.groups.filter { !layout.collapsed.contains($0.id) }
      .flatMap { $0.destinations.filter(layout.isVisible) }
    let next = visible.firstIndex(of: focusedSection ?? selection).map { $0 + offset }
      ?? (offset > 0 ? 0 : visible.count - 1)
    guard visible.indices.contains(next) else { return }
    focusedSection = visible[next]
    activateFromKeyboard(visible[next])
  }

  private func activateFromKeyboard(_ section: SidebarDestination) {
    clickedSection = nil
    selection = section
  }

  private var footer: some View {
    VStack(spacing: 2) {
      Divider()
        .padding(.horizontal, 5)
        .padding(.bottom, 3)
      SidebarActionRow(
        title: AppSection.settings.title, symbol: AppSection.settings.icon,
        isSelected: selection == .settings
      ) {
        selection = .settings
      }
        .guidanceTarget("section-settings")
      SidebarActionRow(
        title: L10n.text("Customize Sidebar"), symbol: "rectangle.leftthird.inset.filled",
        isSecondary: true, action: customize)
        .accessibilityIdentifier("sidebar-customize")
    }
    .padding(.horizontal, 10)
    .padding(.bottom, 8)
  }
}

struct SidebarActionRow: View {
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
          .lineLimit(1).truncationMode(.tail)
      }
      .frame(maxWidth: .infinity, minHeight: 27, alignment: .leading)
      .padding(.horizontal, 6)
      .background(fill, in: RoundedRectangle(cornerRadius: 6))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(title)
    .onHover { isHovered = $0 }
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  private var fill: Color {
    if isSelected { return WorkbenchStyle.teal.opacity(isHovered ? 0.24 : 0.18) }
    return isHovered ? Color.primary.opacity(0.06) : .clear
  }
}
