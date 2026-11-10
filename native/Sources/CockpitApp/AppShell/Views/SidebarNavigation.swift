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
    .safeAreaInset(edge: .bottom, spacing: 0) {
      VStack(alignment: .leading, spacing: 4) {
        Divider()
        Button {
          selection = .settings
        } label: {
          Label(AppSection.settings.title, systemImage: AppSection.settings.icon)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background {
              if selection == .settings {
                RoundedRectangle(cornerRadius: 6).fill(WorkbenchStyle.accent)
              }
            }
            .foregroundStyle(selection == .settings ? Color.white : Color.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection == .settings ? .isSelected : [])
        .guidanceTarget("section-settings")
        Button(action: customize) {
          Label(L10n.text("Customize Sidebar"), systemImage: "rectangle.leftthird.inset.filled")
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("sidebar-customize")
      }
      .padding(.horizontal, 12)
      .padding(.bottom, 8)
      .background(.bar)
    }
  }
}
