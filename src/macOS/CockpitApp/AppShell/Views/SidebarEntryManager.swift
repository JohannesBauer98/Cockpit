import AppContracts
import DesignSystem
import SwiftUI

struct SidebarEntryManager: View {
  let workspace: SidebarWorkspace
  @Binding var layout: SidebarLayout
  let close: () -> Void

  @State private var confirmingReset = false

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 4) {
        Text(L10n.text("Manage Entries"))
          .font(.title2.weight(.semibold))
          .accessibilityAddTraits(.isHeader)
        Text(L10n.text("Hidden entries remain available through Search."))
          .foregroundStyle(.secondary)
      }
      .padding(WorkbenchStyle.panelInset)
      Divider()
      Grid(alignment: .leading, horizontalSpacing: 12) {
        GridRow {
          Text(L10n.text("Visible")).frame(width: 68, alignment: .center)
          Text(L10n.text("Destination")).frame(maxWidth: .infinity, alignment: .leading)
          Text(L10n.text("Group")).frame(width: 200, alignment: .leading)
        }
        .font(.subheadline.weight(.semibold))
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 8)
      .background(.bar)
      Divider()
      ScrollView {
        VStack(spacing: 0) {
          ForEach(SidebarLayout.destinations(for: workspace)) { section in
            row(section)
            Divider()
          }
        }
        .padding(.horizontal, 18)
      }
      .frame(height: 365)
      Divider()
      HStack {
        Button(L10n.text("Restore Default …")) { confirmingReset = true }
        Spacer()
        Button(L10n.text("Close"), action: close)
          .keyboardShortcut(.cancelAction)
      }
      .padding(14)
    }
    .frame(width: 575)
    .alert(L10n.text("Restore the default sidebar?"), isPresented: $confirmingReset) {
      Button(L10n.text("Cancel"), role: .cancel) {}
      Button(L10n.text("Restore Default"), role: .destructive) { layout = SidebarLayout.defaultLayout(for: workspace) }
    } message: {
      Text(L10n.text("Choose Done in the sidebar to save the default layout."))
    }
  }

  private func row(_ section: SidebarDestination) -> some View {
    HStack(spacing: 12) {
      Group {
        if section == .settings {
          Image(systemName: "lock").accessibilityHidden(true)
        } else {
          Toggle(L10n.text("Show %@", section.title), isOn: Binding(
            get: { layout.isVisible(section) },
            set: { if $0 != layout.isVisible(section) { layout.toggleVisibility(section) } }
          ))
          .toggleStyle(.checkbox)
          .labelsHidden()
        }
      }
      .frame(width: 68)
      Label(section.title, systemImage: section.icon)
        .frame(maxWidth: .infinity, alignment: .leading)
      Group {
        if section == .settings {
          Text(L10n.text("Always available")).foregroundStyle(.secondary)
        } else if let group = layout.groupID(for: section) {
          Picker(L10n.text("Group for %@", section.title), selection: Binding(
            get: { layout.groupID(for: section) ?? group },
            set: { layout.move(section, to: $0) }
          )) {
            ForEach(layout.groups) { Text($0.title).tag($0.id) }
          }
          .labelsHidden()
        }
      }
      .frame(width: 200, alignment: .leading)
    }
    .frame(minHeight: 33)
    .accessibilityElement(children: .contain)
  }
}

struct SidebarGroupNameSheet: View {
  let group: SidebarLayout.Group?
  let save: (String) -> Void
  let cancel: () -> Void

  @State private var name: String
  @FocusState private var nameFocused: Bool

  init(group: SidebarLayout.Group?, save: @escaping (String) -> Void, cancel: @escaping () -> Void) {
    self.group = group
    self.save = save
    self.cancel = cancel
    _name = State(initialValue: group?.title ?? "")
  }

  var body: some View {
    let title = L10n.text(group == nil ? "New Group" : "Rename Group")
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    VStack(alignment: .leading, spacing: 12) {
      Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
      TextField(L10n.text("Group Name"), text: $name)
        .focused($nameFocused)
      HStack {
        Spacer()
        Button(L10n.text("Cancel"), role: .cancel, action: cancel)
          .keyboardShortcut(.cancelAction)
        Button(L10n.text(group == nil ? "Create" : "Save")) { save(trimmed) }
          .cockpitProminentButtonStyle()
          .keyboardShortcut(.defaultAction)
          .disabled(trimmed.isEmpty)
      }
    }
    .padding(WorkbenchStyle.panelInset)
    .frame(width: 380)
    .defaultFocus($nameFocused, true)
  }
}

struct SidebarGroupDeleteSheet: View {
  let group: SidebarLayout.Group
  let targets: [SidebarLayout.Group]
  let delete: (String?) -> Void
  let cancel: () -> Void

  @State private var target: String?

  init(
    group: SidebarLayout.Group, targets: [SidebarLayout.Group], delete: @escaping (String?) -> Void,
    cancel: @escaping () -> Void
  ) {
    self.group = group
    self.targets = targets
    self.delete = delete
    self.cancel = cancel
    _target = State(initialValue: targets.first?.id)
  }

  var body: some View {
    SheetLayout(
      title: L10n.text("Delete %@?", group.title), actionTitle: L10n.text("Delete"),
      cancel: cancel, submit: { delete(target) }
    ) {
      if group.entries.isEmpty {
        Text(L10n.text("The group is empty."))
      } else {
        Picker(L10n.text("Move entries to"), selection: $target) {
          ForEach(targets) { Text($0.title).tag(Optional($0.id)) }
        }
      }
    }
    .environment(\.hidesFinancialValues, false)
  }
}
