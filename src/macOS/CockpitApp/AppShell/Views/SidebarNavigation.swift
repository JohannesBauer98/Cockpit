import AppKit
import AppContracts
import DesignSystem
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
                .labelStyle(SidebarLabelStyle(isSelected: selection == section))
                .background {
                  SidebarSelectionAppearance().frame(width: 0, height: 0)
                    .accessibilityHidden(true)
                }
                .listRowBackground(
                  RoundedRectangle(cornerRadius: 6)
                    .fill(selection == section ? WorkbenchStyle.teal.opacity(0.18) : .clear)
                    .padding(.horizontal, 10)
                )
                .help(section.title)
                .tag(section)
                .guidanceTarget("section-" + section.rawValue)
            }
          } header: {
            Text(group.title)
              .lineLimit(1).truncationMode(.tail).help(group.title)
          }
        }
      }
    }
    .listStyle(.sidebar)
    .scrollContentBackground(.hidden)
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

private struct SidebarLabelStyle: LabelStyle {
  let isSelected: Bool

  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 6) {
      configuration.icon.frame(width: 18)
        .foregroundStyle(WorkbenchStyle.teal)
        .accessibilityHidden(true)
      configuration.title
        .foregroundStyle(Color.primary)
        .fontWeight(isSelected ? .semibold : .regular)
        .lineLimit(1).truncationMode(.tail)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// Keeps native list selection and keyboard navigation while SwiftUI draws the green row fill.
private struct SidebarSelectionAppearance: NSViewRepresentable {
  func makeNSView(context: Context) -> SelectionView { SelectionView() }

  func updateNSView(_ view: SelectionView, context: Context) {
    view.updateSelectionAppearance()
  }

  final class SelectionView: NSView {
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      updateSelectionAppearance()
    }

    func updateSelectionAppearance() {
      DispatchQueue.main.async { [weak self] in
        guard let self, self.window != nil else { return }
        var ancestor = self.superview
        while let view = ancestor {
          if let table = view as? NSTableView {
            if table.selectionHighlightStyle != .none {
              table.selectionHighlightStyle = .none
            }
            return
          }
          ancestor = view.superview
        }
      }
    }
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
          .lineLimit(1).truncationMode(.tail)
      }
      .frame(maxWidth: .infinity, minHeight: 27, alignment: .leading)
      .padding(.horizontal, 6)
      .background(fill, in: RoundedRectangle(cornerRadius: 6))
      .contentShape(RoundedRectangle(cornerRadius: 6))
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
