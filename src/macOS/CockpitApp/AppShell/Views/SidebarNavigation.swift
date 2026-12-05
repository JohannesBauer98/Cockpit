import AppContracts
import DesignSystem
import SwiftUI

enum SidebarStyle {
  // Glass can choose a foreground independently of the surrounding workbench appearance.
  static let text = WorkbenchStyle.adaptive(light: (0.12, 0.13, 0.14), dark: (0.92, 0.93, 0.94))
  static let secondary = WorkbenchStyle.adaptive(light: (0.33, 0.35, 0.37), dark: (0.68, 0.72, 0.74))
  static let separator = text.opacity(0.15)
}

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

/// Keep the workspace label and its switcher together at every sidebar width.
struct WorkspaceMenu: View {
  let workspace: SidebarWorkspace
  let select: (SidebarWorkspace) -> Void
  private let workspaces: [SidebarWorkspace] = [.combined, .portfolio, .realEstate]
  @State private var showsWorkspaces = false
  @State private var isHovered = false
  @FocusState private var focusedWorkspace: SidebarWorkspace?

  var body: some View {
    Button {
      showsWorkspaces.toggle()
    } label: {
      HStack(spacing: 8) {
        Image(systemName: workspace.icon)
          .font(.system(size: 16, weight: .semibold))
          .foregroundStyle(WorkbenchStyle.teal)
          .frame(width: 32, height: 32)
          .background(WorkbenchStyle.teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
        VStack(alignment: .leading, spacing: 2) {
          Text("Cockpit Portfolio").font(.headline).foregroundStyle(SidebarStyle.text)
            .minimumScaleFactor(0.82)
          Text(workspace.title).font(.caption).foregroundStyle(SidebarStyle.secondary)
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .layoutPriority(1)
        Spacer(minLength: 4)
        Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.medium))
          .foregroundStyle(SidebarStyle.secondary)
      }
      .padding(.horizontal, 7).padding(.vertical, 5)
      .background(
        SidebarStyle.text.opacity(isHovered || showsWorkspaces ? 0.06 : 0),
        in: RoundedRectangle(cornerRadius: 9))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .help(L10n.text("Switch workspace") + " · " + workspace.title)
    .accessibilityLabel(L10n.text("Switch workspace")).accessibilityValue(workspace.title)
    .accessibilityIdentifier("sidebar.workspace-switcher")
    .popover(isPresented: $showsWorkspaces, arrowEdge: .trailing) {
      VStack(spacing: 4) {
        ForEach(workspaces, id: \.self) { item in
          SelectionOptionRow(title: item.title, symbol: item.icon, selected: workspace == item) {
            choose(item)
          } trailing: {}
          .focusable()
          .focusEffectDisabled()
          .focused($focusedWorkspace, equals: item)
          .overlay {
            if focusedWorkspace == item {
              RoundedRectangle(cornerRadius: 8).strokeBorder(WorkbenchStyle.teal, lineWidth: 1.5)
                .allowsHitTesting(false).accessibilityHidden(true)
            }
          }
          .onKeyPress(.upArrow) { moveFocus(by: -1); return .handled }
          .onKeyPress(.downArrow) { moveFocus(by: 1); return .handled }
          .onKeyPress(.return) { choose(item); return .handled }
          .onKeyPress(.space) { choose(item); return .handled }
        }
      }
      .padding(8)
      .frame(width: 238)
      .onAppear { focusedWorkspace = workspace }
      .onExitCommand { showsWorkspaces = false }
    }
    .padding(.horizontal, 9)
    .padding(.top, 8)
    .padding(.bottom, 4)
  }

  private func moveFocus(by offset: Int) {
    guard let index = workspaces.firstIndex(of: focusedWorkspace ?? workspace),
      workspaces.indices.contains(index + offset)
    else { return }
    focusedWorkspace = workspaces[index + offset]
  }

  private func choose(_ item: SidebarWorkspace) {
    showsWorkspaces = false
    select(item)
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
                Text(group.title).font(.caption.weight(.semibold)).foregroundStyle(SidebarStyle.secondary)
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
      Rectangle().fill(SidebarStyle.separator).frame(height: 1)
        .padding(.horizontal, 5)
        .padding(.bottom, 3)
        .accessibilityHidden(true)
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
          .foregroundStyle(isSecondary ? SidebarStyle.secondary : WorkbenchStyle.teal)
          .accessibilityHidden(true)
        Text(title)
          .fontWeight(isSelected ? .semibold : .regular)
          .foregroundStyle(isSecondary ? SidebarStyle.secondary : SidebarStyle.text)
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
    return isHovered ? SidebarStyle.text.opacity(0.06) : .clear
  }
}
