import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import PortfolioIO
import SwiftUI

struct PhoneDashboardEditor: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var expected: DocumentStamp
  @State private var original: Dashboard?
  @State private var draft: Dashboard
  @State private var presented: EditorSheet?
  @State private var profilePath: [ProfileEditor] = []
  @State private var layoutMoved = false
  @State private var deleting = false
  @State private var showsWidgetPreview = false
  @State private var deletingWidget = false
  @State private var saving = false
  @State private var validating = false
  @State private var validation: Task<Void, Never>?
  let onSave: (String) -> Void
  let close: () -> Void

  init(
    original: Dashboard?, stamp: DocumentStamp, initialWidget: DashboardPosition? = nil,
    onSave: @escaping (String) -> Void, close: @escaping () -> Void
  ) {
    _expected = State(initialValue: stamp)
    _original = State(initialValue: original)
    _draft = State(initialValue: original ?? Dashboard(id: UUID().uuidString, name: "",
      columns: [DashboardColumn(widgets: [newDashboardWidget(.assetChart)])]))
    _presented = State(initialValue: initialWidget.map { .widget($0) })
    self.onSave = onSave
    self.close = close
  }

  private enum EditorSheet: Identifiable {
    case preview
    case library(Int)
    case widget(DashboardPosition)

    var id: String {
      switch self {
      case .preview: "preview"
      case .library(let column): "library-\(column)"
      case .widget(let position): "widget-\(position.column)-\(position.widget)"
      }
    }
  }

  private struct ProfileEditor: Hashable {
    let set: ChartProfileSet
    let profileID: String?
    let stamp: DocumentStamp

    func hash(into hasher: inout Hasher) {
      hasher.combine(set)
      hasher.combine(profileID)
      hasher.combine(stamp.identity)
      hasher.combine(stamp.revision)
    }
  }

  var body: some View {
    PhoneTaskLayout {
      FinancialContent(minHeight: 120) {
        PhoneCard {
          PhoneField(label: L10n.text("Name"), value: $draft.name).padding(13)
        }
        PhoneAction(title: L10n.text("Preview"), symbol: "rectangle.on.rectangle", prominent: false) {
          presented = .preview
        }
        ForEach(draft.columns.indices, id: \.self) { index in
          column(index)
        }
        PhoneAction(title: L10n.text("Add Column"), symbol: "rectangle.split.2x1", prominent: false) {
          guard draft.columns.count < 8 else { return }
          draft.columns.append(DashboardColumn())
        }.disabled(draft.columns.count >= 8)
        if original != nil {
          Button(L10n.text("Delete Dashboard …"), role: .destructive) { deleting = true }
            .buttonStyle(.bordered).disabled(model.stamp != expected)
        }
      }.disabled(validating)
    } footer: {
      if validating { ProgressView(L10n.text("Checking Layout…")) }
      PhoneAction(title: L10n.text("Save"), symbol: "checkmark", action: { Task { await save() } })
        .accessibilityIdentifier("phone.dashboard.save")
        .disabled(hidden || WorkbenchFormat.trimmed(draft.name).isEmpty || model.stamp != expected || validating)
    }
      .sheet(item: $presented) { sheet in
        switch sheet {
        case .preview:
          NavigationStack {
            ScrollView {
              PhoneDashboardWidgets(dashboard: draft, onSecurity: { _ in }).padding(16)
            }
            .navigationTitle(L10n.text("Preview"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(L10n.text("Done")) { presented = nil } }
          }
        case .library(let index):
          PhoneDashboardLibrary { kind in
            guard !hidden, draft.columns.indices.contains(index) else { return }
            draft.columns[index].widgets.append(newDashboardWidget(kind))
            presented = nil
          }
        case .widget(let position):
          if contains(position) {
            widgetSettings(position)
              .onDisappear { profilePath = [] }
          }
        }
      }
      .confirmationDialog(L10n.text("Delete Dashboard …"), isPresented: $deleting, titleVisibility: .visible) {
        Button(L10n.text("Delete"), role: .destructive, action: { Task { await delete() } })
      }
      .disabled(saving)
      .interactiveDismissDisabled(saving || validating)
      .onDisappear { validation?.cancel() }
  }

  private func column(_ index: Int) -> some View {
    PhoneSection(L10n.text("Column %@", String(index + 1))) {
      PhoneCard {
        HStack {
          Stepper(L10n.text("Column weight: %@", String(draft.columns[index].weight)),
            value: $draft.columns[index].weight, in: 1...1000)
          Menu {
            Button(L10n.text("Move Column Left")) { moveColumn(index, by: -1) }.disabled(index == 0)
            Button(L10n.text("Move Column Right")) { moveColumn(index, by: 1) }
              .disabled(index == draft.columns.count - 1)
            Button(L10n.text("Remove Column"), role: .destructive) { draft.columns.remove(at: index) }
          } label: {
            Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
          }.accessibilityLabel(L10n.text("Actions for %@", L10n.text("Column %@", String(index + 1))))
        }.padding(.horizontal, 13)
        ForEach(draft.columns[index].widgets.indices, id: \.self) { row in
          widgetRow(DashboardPosition(column: index, widget: row))
          Divider().padding(.leading, 13)
        }
        Button {
          presented = .library(index)
        } label: {
          PhoneRow(title: L10n.text("Add widget"), symbol: "plus", next: true)
        }.buttonStyle(.plain).accessibilityIdentifier("phone.dashboard.add.\(index)")
      }
    }
  }

  private func widgetRow(_ position: DashboardPosition) -> some View {
    let widget = draft.columns[position.column].widgets[position.widget]
    let title = widgetTitle(widget)
    return HStack(spacing: 4) {
      Button {
        presented = .widget(position)
      } label: {
        PhoneRow(title: title, symbol: "rectangle.3.group", next: true)
      }.buttonStyle(.plain)
        .accessibilityIdentifier("phone.dashboard.widget.\(position.column).\(position.widget)")
      Menu {
        Button(L10n.text("Move Up")) { moveWidget(position, column: position.column, row: position.widget - 1) }
          .disabled(position.widget == 0)
        Button(L10n.text("Move Down")) { moveWidget(position, column: position.column, row: position.widget + 1) }
          .disabled(position.widget == draft.columns[position.column].widgets.count - 1)
        ForEach(draft.columns.indices.filter { $0 != position.column }, id: \.self) { destination in
          Button(L10n.text("To End of Column %@", String(destination + 1))) {
            moveWidget(position, column: destination, row: draft.columns[destination].widgets.count)
          }
        }
        Button(L10n.text("Remove Widget"), role: .destructive) {
          if contains(position) { draft.columns[position.column].widgets.remove(at: position.widget) }
        }
      } label: {
        Image(systemName: "ellipsis").frame(minWidth: 44, minHeight: 44)
      }.accessibilityLabel(L10n.text("Actions for %@", title))
        .accessibilityIdentifier("phone.dashboard.widget.menu.\(position.column).\(position.widget)")
    }.padding(.trailing, 8)
  }

  private func widgetSettings(_ position: DashboardPosition) -> some View {
    let widget = draft.columns[position.column].widgets[position.widget]
    return NavigationStack(path: $profilePath) {
      VStack(spacing: 0) {
        if DashboardWidgetKind(rawValue: widget.type) != nil {
          Button {
            showsWidgetPreview.toggle()
          } label: {
            PhoneCompactLabel(title: L10n.text("Preview"), symbol: "rectangle.on.rectangle")
          }
          .buttonStyle(.plain)
          .frame(maxWidth: .infinity, alignment: .trailing)
          .padding(.horizontal, 16)
          .accessibilityAddTraits(showsWidgetPreview ? .isSelected : [])
          .accessibilityIdentifier("phone.dashboard.widget.preview")
        }
        if showsWidgetPreview, contains(position) {
          ScrollView {
            PhoneDashboardWidgets(dashboard: widgetPreview(position), onSecurity: { _ in })
              .padding(16)
          }
        } else {
          Form {
            if DashboardWidgetKind(rawValue: widget.type) != nil {
              Section {
                FinancialContent(minHeight: 70) {
                  DashboardWidgetSettings(widget: Binding(
                    get: { contains(position) ? draft.columns[position.column].widgets[position.widget] : widget },
                    set: { if !hidden && contains(position) { draft.columns[position.column].widgets[position.widget] = $0 } }),
                    document: model.document, defaultPeriod: draft.configuration["REPORTING_PERIOD"] ?? "L1Y0",
                    manageProfiles: { set, id in
                      guard !hidden, model.stamp == expected else { return }
                      profilePath.append(ProfileEditor(set: set, profileID: id, stamp: expected))
                    })
                }
              } header: {
                Text(L10n.text("Column %@", String(position.column + 1)))
              } footer: {
                Text(L10n.text("Changes appear in the preview."))
              }
            } else {
              Text(L10n.text("This Portfolio Performance element is not yet available here. Its XML configuration is preserved."))
            }
          }
        }
        if !hidden {
          Divider()
          Button(role: .destructive) { deletingWidget = true } label: {
            Label(L10n.text("Remove Widget"), systemImage: "trash")
              .frame(maxWidth: .infinity, minHeight: 44)
          }
          .accessibilityIdentifier("phone.dashboard.widget.remove")
          .disabled(model.stamp != expected)
        }
      }
      .onAppear { showsWidgetPreview = false }
      .navigationTitle(widgetTitle(widget))
      .toolbar { Button(L10n.text("Done")) { presented = nil } }
      .confirmationDialog(L10n.text("Remove Widget"), isPresented: $deletingWidget, titleVisibility: .visible) {
        Button(L10n.text("Remove Widget"), role: .destructive) {
          guard !hidden, model.stamp == expected, contains(position) else { return }
          draft.columns[position.column].widgets.remove(at: position.widget)
          presented = nil
        }.accessibilityIdentifier("phone.dashboard.widget.confirm-remove")
        Button(L10n.text("Cancel"), role: .cancel) {}
      }
      .navigationDestination(for: ProfileEditor.self) { editor in
        PhoneChartProfiles(document: model.document, stamp: editor.stamp, initialSet: editor.set,
          initialProfileId: editor.profileID, dashboardDraftProfileIDs: dashboardProfileIDs(in: draft.columns),
          onSave: { _ in
            // The profile editor verifies this stamp before its synchronous write.
            // Only that save can advance the dashboard draft to the new revision.
            if expected == editor.stamp, model.stamp.identity == editor.stamp.identity {
              expected = model.stamp
            }
            profilePath = []
          })
          .navigationTitle(L10n.text("Chart Profiles"))
          .navigationBarTitleDisplayMode(.inline)
          .navigationBarBackButtonHidden()
          .toolbar {
            ToolbarItem(placement: .cancellationAction) {
              Button(L10n.text("Cancel")) { profilePath = [] }
                .accessibilityIdentifier("phone.dashboard.profile.cancel")
            }
          }
      }
    }
  }

  private func widgetPreview(_ position: DashboardPosition) -> Dashboard {
    var preview = draft
    var column = draft.columns[position.column]
    column.widgets = [column.widgets[position.widget]]
    preview.columns = [column]
    return preview
  }

  private func contains(_ position: DashboardPosition) -> Bool {
    draft.columns.indices.contains(position.column) && draft.columns[position.column].widgets.indices.contains(position.widget)
  }

  private func moveColumn(_ index: Int, by offset: Int) {
    if moveDashboardColumn(from: index, to: index + offset, in: &draft.columns) { layoutMoved = true }
  }

  private func moveWidget(_ from: DashboardPosition, column: Int, row: Int) {
    let to = DashboardPosition(column: column, widget: row)
    if moveDashboardWidget(from: from, to: to, in: &draft.columns) { layoutMoved = true }
  }

  private func save() async {
    guard !saving, !hidden, !validating, model.session.requireCurrentDocument(expected) else { return }
    do {
      var copy = draft
      copy.name = try WorkbenchFormat.validatedName(copy.name)
      var document = model.document
      try updateDashboardDraft(copy, original: original, in: &document)
      if !layoutMoved {
        await finishSave(document)
        return
      }
      let candidate = document
      validating = true
      validation = Task {
        defer { validating = false; validation = nil }
        do {
          try await calculateReport { try validatePortfolioXMLMutation(candidate) }
          guard !Task.isCancelled, !hidden, model.session.requireCurrentDocument(expected) else { return }
          await finishSave(candidate)
        } catch is CancellationError {
          return
        } catch {
          model.error = error.localizedDescription
        }
      }
    } catch { model.error = error.localizedDescription }
  }

  private func finishSave(_ document: PortfolioDocument) async {
    saving = true
    defer { saving = false }
    if await model.session.saveDocumentInBackground(document,
        description: layoutMoved ? "Dashboard-Layout gespeichert" : "Dashboard gespeichert", expected: expected) {
      onSave(draft.id)
    }
  }

  private func delete() async {
    guard !saving, !validating, !hidden, let original, model.session.requireCurrentDocument(expected) else { return }
    saving = true
    defer { saving = false }
    if await model.session.saveEditorChangesInBackground("Dashboard gelöscht", statusMessage: nil,
      { $0.dashboards.removeAll { $0.id == original.id } }) { close() }
  }
}

private struct PhoneDashboardLibrary: View {
  @Environment(\.dismiss) private var dismiss
  @State private var category = DashboardLibraryCategory.all
  @State private var query = ""
  let add: (DashboardWidgetKind) -> Void

  var body: some View {
    NavigationStack {
      List {
        Picker(L10n.text("Category"), selection: $category) {
          ForEach(DashboardLibraryCategory.allCases, id: \.self) { Text($0.title).tag($0) }
        }.pickerStyle(.segmented).controlSize(.small)
          .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
        ForEach(DashboardLibraryCategory.widgets(matching: query, category: category)) { kind in
          Button { add(kind) } label: { Label(kind.label, systemImage: "plus.circle") }
            .accessibilityIdentifier("phone.dashboard.library.\(kind.rawValue)")
        }
      }
      .searchable(text: $query, prompt: L10n.text("Search"))
      .navigationTitle(L10n.text("Add widget"))
      .toolbar { Button(L10n.text("Cancel")) { dismiss() } }
    }
  }
}
