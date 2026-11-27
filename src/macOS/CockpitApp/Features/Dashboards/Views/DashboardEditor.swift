import AppContracts
import AppInterface
import DesignSystem
import PortfolioCore
import PortfolioIO
import SwiftUI

package struct DashboardEditor: View {
  package let row: Dashboard?
  @ObservedObject package var model: FeatureModel
  package let onClose: () -> Void
  package let onSave: (String) -> Void
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  @FocusState private var searchFocused: Bool
  @State private var saving = false
  @State private var identity: UUID
  @State private var name: String
  @State private var columns: [DashboardColumn]
  @State private var targetColumn = 0
  @State private var selectedWidget: DashboardPosition?
  @State private var inspector = Inspector.library
  @State private var filter = DashboardLibraryCategory.all
  @State private var query = ""
  @State private var layout = UUID()
  @State private var error: String?
  @State private var deleting = false
  @State private var movedLayout = false
  @State private var validation: LayoutValidation?
  @State private var preview: Preview?
  @State private var drag: DashboardEditorDrag?
  @State private var dropFrames = DashboardDropFrames.defaultValue
  @State private var profileEditor: ProfileEditor?

  private enum Inspector: Hashable { case library, settings }

  private struct ProfileEditor: Identifiable {
    let id = UUID()
    let set: ChartProfileSet
    let profileID: String?
  }

  private struct LayoutValidation: Identifiable {
    let id = UUID()
    let dashboardId: String
    let document: PortfolioDocument
    let stamp: DocumentStamp
  }

  private struct PreviewKey: Equatable {
    let analysis: AnalysisKey
    let widgets: [[DashboardWidget]]
  }

  private struct Preview {
    let key: PreviewKey
    var reports: [DashboardPosition: DashboardReportResult] = [:]
    var error: String?
  }

  package init(
    row: Dashboard?, model: FeatureModel, startsEditingChart: Bool = false,
    onClose: @escaping () -> Void,
    onSave: @escaping (String) -> Void
  ) {
    self.row = row
    self.model = model
    self.onClose = onClose
    self.onSave = onSave
    _identity = State(initialValue: model.documentIdentity)
    _name = State(initialValue: row?.name ?? "")
    _columns = State(
      initialValue: row?.columns ?? [
        DashboardColumn(widgets: [
          newDashboardWidget(.totalSum),
          newDashboardWidget(.assetChart),
          newDashboardWidget(.earnings)
        ]),
        DashboardColumn(widgets: [
          newDashboardWidget(.ttwr),
          newDashboardWidget(.returnChart),
          newDashboardWidget(.topContributors)
        ])
      ])
    if startsEditingChart, let row {
      for (column, layoutColumn) in row.columns.enumerated() {
        if let widget = layoutColumn.widgets.firstIndex(where: {
          let kind = DashboardWidgetKind(rawValue: $0.type)
          return kind == .returnChart || kind == .assetChart
        }) {
          _selectedWidget = State(initialValue: DashboardPosition(column: column, widget: widget))
          _inspector = State(initialValue: .settings)
          break
        }
      }
    }
  }

  package var body: some View {
    let request = validation
    let key = previewKey
    VStack(alignment: .leading, spacing: 14) {
      PageTitle(
        title: row == nil ? L10n.text("Add Dashboard") : L10n.text("Edit Dashboard"),
        subtitle: L10n.text("Arrange columns and customize widgets.")
      ) {
        if row != nil {
          Menu {
            Button(L10n.text("Delete Dashboard …"), role: .destructive) { deleting = true }
              .disabled(hidesFinancialValues)
          } label: {
            Image(systemName: "ellipsis.circle")
          }
          .accessibilityLabel(L10n.text("Dashboard Actions"))
          .menuIndicator(.hidden)
          .menuStyle(.borderlessButton)
          .fixedSize()
        }
        Button(L10n.text("Cancel"), action: onClose).keyboardShortcut(.cancelAction)
        Button(L10n.text("Save"), action: save)
          .cockpitProminentButtonStyle()
          .keyboardShortcut("s", modifiers: .command)
          .disabled(hidesFinancialValues)
          .accessibilityIdentifier("dashboard-editor-save")
        if request != nil {
          ProgressView().controlSize(.small).accessibilityLabel(L10n.text("Checking"))
        }
      }
      .fixedSize(horizontal: false, vertical: true)
      .layoutPriority(1)
      if let error {
        DataWarnings(
          title: L10n.text("Action Failed"),
          messages: [hidesFinancialValues ? FinancialVisibility.hiddenLabel : error])
      }
      GeometryReader { geometry in
        let gap: CGFloat = 16
        let inspectorWidth = min(350, max(270, geometry.size.width * 0.32))
        let canvasWidth = max(0, geometry.size.width - inspectorWidth - gap)
        HStack(alignment: .top, spacing: gap) {
          VStack(alignment: .leading, spacing: 12) {
            canvasToolbar
              .fixedSize(horizontal: false, vertical: true)
              .layoutPriority(1)
            if let failure = currentPreview?.error {
              DataWarnings(
                title: L10n.text("Could Not Calculate Dashboard"),
                messages: [hidesFinancialValues ? FinancialVisibility.hiddenLabel : failure])
            }
            canvas
          }
          .frame(width: canvasWidth, height: geometry.size.height, alignment: .topLeading)
          .clipped()
          inspectorPane
            .frame(width: inspectorWidth, height: geometry.size.height, alignment: .topLeading)
            .clipped()
        }
        .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
      }
      .clipped()
    }
    .frame(maxHeight: .infinity, alignment: .topLeading)
    .coordinateSpace(name: DashboardEditorSpace.name)
    .onPreferenceChange(DashboardDropFrames.self) { dropFrames = $0 }
    .overlay(alignment: .topLeading) {
      if let drag {
        Label(drag.title, systemImage: drag.symbol)
          .font(.subheadline.weight(.semibold))
          .padding(9)
          .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: 8))
          .shadow(color: .black.opacity(0.18), radius: 5, y: 3)
          .offset(x: drag.location.x + 10, y: drag.location.y + 12)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
    }
    .disabled(request != nil || saving)
    .confirmationDialog(L10n.text("Delete dashboard?"), isPresented: $deleting) {
      Button(L10n.text("Delete"), role: .destructive, action: removeDashboard)
    }
    .sheet(item: $profileEditor) { editor in
      ChartProfilesSheet(
        model: model, initialSet: editor.set, initialProfileId: editor.profileID,
        dashboardDraftProfileIDs: dashboardProfileIDs(in: columns), onSave: { _ in })
    }
    .task(id: request?.id) { if let request { await validateLayout(request) } }
    .task(id: key) { await loadPreview(key) }
    .onChange(of: model.documentIdentity) { _, _ in if !sameProject { onClose() } }
    .onChange(of: model.databaseReady) { _, _ in if !sameProject { onClose() } }
  }

  private var sameProject: Bool { model.databaseReady && identity == model.documentIdentity }

  private var previewKey: PreviewKey {
    PreviewKey(
      analysis: AnalysisKey(model, selection: String(visibility.includes(retired: true))),
      widgets: columns.map(\.widgets))
  }

  private var currentPreview: Preview? {
    !previewsReportLoading && preview?.key == previewKey ? preview : nil
  }

  private var canvasToolbar: some View {
    Panel {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 12) {
          nameField.frame(minWidth: 152, maxWidth: 340)
          Spacer(minLength: 0)
          addColumnButton
        }
        VStack(alignment: .leading, spacing: 8) {
          nameField
          addColumnButton
        }
      }
      .padding(12)
    }
  }

  private var nameField: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(L10n.text("Name")).font(.caption).accessibilityHidden(true)
      TextField(L10n.text("Name"), text: $name)
        .textFieldStyle(.roundedBorder)
        .accessibilityIdentifier("dashboard-editor-name")
    }
  }

  private var addColumnButton: some View {
    Button {
      columns.append(DashboardColumn())
      layout = UUID()
      browse(column: columns.count - 1)
    } label: {
      Label(L10n.text("Add Column"), systemImage: "plus")
    }
    .buttonStyle(.bordered)
    .fixedSize()
    .disabled(columns.count >= 8)
  }

  private var canvas: some View {
    GeometryReader { geometry in
      Group {
        if columns.isEmpty {
          insertionTarget(column: 0, slot: 0) {
            Panel {
              EmptyPanel(
                L10n.text("This Dashboard Is Empty"),
                L10n.text("Add a column or choose a widget from the library."),
                symbol: "rectangle.3.group")
            }
          }
          .padding(1)
        } else {
          let spacing: CGFloat = 12
          let available = geometry.size.width - spacing * CGFloat(columns.count - 1) - 2
          let widths = columnWidths(available)
          ScrollViewReader { scroll in
            ScrollView([.horizontal, .vertical]) {
              HStack(alignment: .top, spacing: spacing) {
                ForEach(columns.indices, id: \.self) { index in
                  column(index).frame(width: widths[index]).id(index)
                }
              }
              .padding(1)
              .padding(.bottom, 8)
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .clipped()
            .onChange(of: columns.count) { old, count in
              if count > old { scroll.scrollTo(count - 1, anchor: .trailing) }
            }
            .onChange(of: selectedWidget) { _, position in
              if let position { scroll.scrollTo(position) }
            }
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .dashboardDropFrame(.viewport)
    }
  }

  private func columnWidths(_ available: CGFloat) -> [CGFloat] {
    let minimum: CGFloat = 215
    let extra = max(0, available - minimum * CGFloat(columns.count))
    let weights = columns.map { CGFloat(max(1, $0.weight)) }
    let total = weights.reduce(0, +)
    return weights.map { minimum + extra * $0 / total }
  }

  private func column(_ index: Int) -> some View {
    let column = columns[index]
    return VStack(spacing: 0) {
      HStack {
        Text(columnTitle(index)).font(.headline).accessibilityAddTraits(.isHeader)
        Spacer()
        columnMenu(index)
      }
      .padding(.horizontal, 10).padding(.vertical, 8)
      Divider()
      LazyVStack(spacing: 0) {
        ForEach(column.widgets.indices, id: \.self) { position in
          let location = DashboardPosition(column: index, widget: position)
          insertionTarget(column: index, slot: position) {
            Color.clear.frame(height: 18)
          }
          widgetCard(column.widgets[position], at: location).id(location)
        }
        insertionTarget(column: index, slot: column.widgets.count) {
          Button {
            browse(column: index)
          } label: {
            Label(L10n.text("Add Widget"), systemImage: "plus")
              .frame(maxWidth: .infinity, minHeight: 36)
              .background {
                RoundedRectangle(cornerRadius: 8)
                  .strokeBorder(
                    .secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4]))
              }
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier("dashboard-editor-add-to-column-\(index)")
        }
        .padding(.top, 10)
      }
      .padding(.horizontal, 8).padding(.bottom, 10)
    }
    .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
    .overlay {
      RoundedRectangle(cornerRadius: 12)
        .strokeBorder(
          inspector == .library && index == targetColumn
            ? WorkbenchStyle.teal.opacity(0.5) : WorkbenchStyle.panelBorder
        )
        .allowsHitTesting(false)
    }
  }

  private func columnMenu(_ index: Int) -> some View {
    Menu {
      Button(L10n.text("Move Column Left")) { moveColumn(index, by: -1) }.disabled(index == 0)
      Button(L10n.text("Move Column Right")) { moveColumn(index, by: 1) }
        .disabled(index == columns.count - 1)
      Divider()
      Stepper(
        L10n.text("Column weight: %@", String(columns[index].weight)),
        value: $columns[index].weight, in: 1...1000)
      Button(L10n.text("Remove Column"), role: .destructive) {
        columns.remove(at: index)
        layout = UUID()
        browse(column: min(index, max(0, columns.count - 1)), focus: false)
      }
    } label: {
      Image(systemName: "ellipsis")
    }
    .menuIndicator(.hidden)
    .menuStyle(.borderlessButton)
    .fixedSize()
    .accessibilityLabel(L10n.text("Actions for %@", columnTitle(index)))
  }

  private func insertionTarget<Content: View>(
    column: Int, slot: Int, @ViewBuilder content: () -> Content
  ) -> some View {
    let position = DashboardPosition(column: column, widget: slot)
    let targeted = drag.flatMap { dropSlot(at: $0.location) } == position
    return content()
      .frame(maxWidth: .infinity)
      .dashboardDropFrame(.slot(position))
      .overlay {
        if targeted {
          RoundedRectangle(cornerRadius: 6).fill(WorkbenchStyle.teal.opacity(0.18))
          RoundedRectangle(cornerRadius: 6).strokeBorder(WorkbenchStyle.teal, lineWidth: 2)
        }
      }
      .overlay(alignment: .trailing) {
        if targeted {
          Text(L10n.text("Drop Here"))
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .foregroundStyle(.white)
            .background(WorkbenchStyle.accent, in: Capsule())
        }
      }
  }

  private func widgetCard(_ widget: DashboardWidget, at position: DashboardPosition) -> some View {
    let selected = selectedWidget == position
    let title = editorTitle(widget)
    return VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 6) {
        Image(systemName: "line.3.horizontal")
          .font(.caption)
          .foregroundStyle(.secondary)
          .frame(width: 26, height: 26)
          .contentShape(Rectangle())
          .dashboardDrag(
            .widget(position), title: title, symbol: "rectangle",
            changed: updateDrag, ended: finishDrag, cancelled: cancelDrag
          )
          .help(L10n.text("Drag to move the widget"))
          .accessibilityHidden(true)
        Button {
          select(position)
        } label: {
          Text(title).font(.subheadline.weight(.semibold)).lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("dashboard-editor-widget-\(position.column)-\(position.widget)")
        widgetMenu(position)
      }
      widgetPreview(widget, at: position)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    .padding(12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(selected ? WorkbenchStyle.accent.opacity(0.06) : WorkbenchStyle.panel,
      in: RoundedRectangle(cornerRadius: 9))
    .overlay {
      RoundedRectangle(cornerRadius: 9)
        .strokeBorder(
          selected ? WorkbenchStyle.teal : WorkbenchStyle.panelBorder, lineWidth: selected ? 2 : 1
        )
        .allowsHitTesting(false)
    }
    .contentShape(Rectangle())
    .onTapGesture { select(position) }
  }

  @ViewBuilder private func widgetPreview(_ widget: DashboardWidget, at position: DashboardPosition)
    -> some View
  {
    switch DashboardWidgetKind(rawValue: widget.type) {
    case .heading, .collapsibleSection:
      EmptyView()
    case .spacer:
      Image(systemName: "arrow.up.and.down").font(.caption).foregroundStyle(.secondary)
    case .description:
      FinancialValue(widget.label ?? "").font(.caption).lineLimit(3)
    case .currentDate:
      Text(
        Date.now.formatted(.dateTime.day().month(.wide).year().locale(AppLanguage.current.locale))
      )
      .font(.caption).foregroundStyle(.secondary)
    case let kind?:
      if let report = currentPreview?.reports[position] {
        DashboardReportView(
          report: report.report, kind: kind, configuration: widget.configuration,
          currency: model.document.baseCurrency, compact: true, onSecurity: { _ in })
      } else if currentPreview == nil {
        DashboardWidgetLoading(kind: kind, configuration: widget.configuration, compact: true)
      }
    case nil:
      unsupportedDashboardWidget(widget)
    }
  }

  private func widgetMenu(_ position: DashboardPosition) -> some View {
    Menu {
      Button(L10n.text("Move Up")) {
        moveWidget(
          position, to: DashboardPosition(column: position.column, widget: position.widget - 1))
      }.disabled(position.widget == 0)
      Button(L10n.text("Move Down")) {
        moveWidget(
          position, to: DashboardPosition(column: position.column, widget: position.widget + 1))
      }.disabled(position.widget == columns[position.column].widgets.count - 1)
      ForEach(columns.indices.filter { $0 != position.column }, id: \.self) { destination in
        Button(L10n.text("To End of Column %@", String(destination + 1))) {
          moveWidget(
            position,
            to: DashboardPosition(column: destination, widget: columns[destination].widgets.count))
        }
      }
      Divider()
      Button(L10n.text("Remove Widget"), role: .destructive) { removeWidget(position) }
    } label: {
      Image(systemName: "ellipsis")
    }
    .menuIndicator(.hidden)
    .menuStyle(.borderlessButton)
    .fixedSize()
    .accessibilityLabel(
      L10n.text("Actions for %@", editorTitle(columns[position.column].widgets[position.widget])))
  }

  private var inspectorPane: some View {
    Panel {
      VStack(alignment: .leading, spacing: 0) {
        Picker(L10n.text("Dashboard Inspector"), selection: $inspector) {
          Text(L10n.text("Widgets")).tag(Inspector.library)
          Text(L10n.text("Settings")).tag(Inspector.settings)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(12)
        .fixedSize(horizontal: false, vertical: true)
        .layoutPriority(1)
        .accessibilityIdentifier("dashboard-inspector-tabs")
        Divider()
        if inspector == .library {
          DashboardWidgetLibrary(
            columnCount: columns.count, targetColumn: $targetColumn,
            filter: $filter, query: $query, searchFocused: $searchFocused,
            dragChanged: updateDrag, dragEnded: finishDrag, dragCancelled: cancelDrag
          ) { kind in
            let slot =
              columns.indices.contains(targetColumn) ? columns[targetColumn].widgets.count : 0
            _ = insert(kind, column: targetColumn, slot: slot)
          }
          .padding(WorkbenchStyle.panelInset)
        } else if let position = selectedWidget, contains(position) {
          widgetSettings(position).id(position)
        } else {
          Text(L10n.text("Select a widget to edit its settings."))
            .font(.subheadline).foregroundStyle(.secondary)
            .padding(WorkbenchStyle.panelInset)
        }
      }
      .frame(maxHeight: .infinity, alignment: .top)
    }
  }

  private func widgetSettings(_ position: DashboardPosition) -> some View {
    let widget = columns[position.column].widgets[position.widget]
    let editingLayout = layout
    let binding = Binding(
      get: {
        layout == editingLayout && contains(position)
          ? columns[position.column].widgets[position.widget] : widget
      },
      set: { value in
        guard layout == editingLayout, contains(position) else { return }
        columns[position.column].widgets[position.widget] = value
      })
    let kind = DashboardWidgetKind(rawValue: widget.type)
    let settings = DashboardWidgetSettings(
      widget: binding, document: model.document,
      defaultPeriod: row?.configuration["REPORTING_PERIOD"] ?? "L1Y0",
      manageProfiles: { set, id in
        guard sameProject else { return }
        profileEditor = ProfileEditor(set: set, profileID: id)
      })
    return VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .top, spacing: 9) {
        Image(systemName: kind.map { DashboardLibraryCategory.category(for: $0).symbol }
          ?? "rectangle.3.group")
          .font(.title3).foregroundStyle(WorkbenchStyle.teal).accessibilityHidden(true)
        PanelTitle(editorTitle(widget), columnTitle(position.column))
      }
      .padding(.horizontal, WorkbenchStyle.panelInset)
      .padding(.vertical, 12)
      .fixedSize(horizontal: false, vertical: true)
      Divider()
      Group {
        if kind == .returnChart || kind == .assetChart {
          ScrollView {
            settings.padding(WorkbenchStyle.panelInset)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
        } else {
          Form { settings }
            .formStyle(.grouped)
        }
      }
      .frame(maxHeight: .infinity, alignment: .top)
      .clipped()
      Divider()
      VStack(alignment: .leading, spacing: 8) {
        Text(L10n.text("Changes appear in the preview."))
          .font(.caption).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        Button(role: .destructive) { removeWidget(position) } label: {
          Label(L10n.text("Remove Widget"), systemImage: "trash")
            .foregroundStyle(WorkbenchStyle.negative)
        }
      }
      .padding(.horizontal, WorkbenchStyle.panelInset)
      .padding(.vertical, 10)
      .fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityIdentifier("dashboard-widget-settings")
  }

  private func editorTitle(_ widget: DashboardWidget) -> String {
    if DashboardWidgetKind(rawValue: widget.type) == .description {
      return DashboardWidgetKind.description.label
    }
    return widgetTitle(widget)
  }

  private func columnTitle(_ index: Int) -> String { L10n.text("Column %@", String(index + 1)) }

  private func contains(_ position: DashboardPosition) -> Bool {
    columns.indices.contains(position.column)
      && columns[position.column].widgets.indices.contains(position.widget)
  }

  private func browse(column: Int, focus: Bool = true) {
    targetColumn = column
    selectedWidget = nil
    inspector = .library
    if focus {
      query = ""
      filter = .all
      searchFocused = true
    }
  }

  private func select(_ position: DashboardPosition) {
    selectedWidget = position
    targetColumn = position.column
    inspector = .settings
  }

  private func moveColumn(_ index: Int, by offset: Int) {
    let destination = index + offset
    guard moveDashboardColumn(from: index, to: destination, in: &columns) else { return }
    layout = UUID()
    movedLayout = true
    browse(column: destination, focus: false)
  }

  private func moveWidget(_ source: DashboardPosition, to destination: DashboardPosition) {
    guard moveDashboardWidget(from: source, to: destination, in: &columns) else { return }
    finishMove(to: destination)
  }

  private func finishMove(to position: DashboardPosition) {
    layout = UUID()
    movedLayout = true
    select(position)
  }

  private func removeWidget(_ position: DashboardPosition) {
    guard contains(position) else { return }
    columns[position.column].widgets.remove(at: position.widget)
    layout = UUID()
    browse(column: position.column, focus: false)
  }

  private func dropSlot(at location: CGPoint) -> DashboardPosition? {
    guard dropFrames[.viewport]?.contains(location) == true else { return nil }
    return dropFrames.first { region, frame in
      if case .slot = region { return frame.contains(location) }
      return false
    }.flatMap { entry in
      guard case .slot(let position) = entry.key else { return nil }
      return position
    }
  }

  private func updateDrag(_ value: DashboardEditorDrag) { drag = value }

  private func cancelDrag(_ item: DashboardEditorDrag.Item) {
    if drag?.item == item { drag = nil }
  }

  private func finishDrag(_ item: DashboardEditorDrag.Item, at location: CGPoint) {
    drag = nil
    guard sameProject, validation == nil, let slot = dropSlot(at: location) else { return }
    switch item {
    case .library(let kind):
      _ = insert(kind, column: slot.column, slot: slot.widget)
    case .widget(let source):
      guard let destination = dashboardWidgetDestination(from: source, at: slot, in: columns)
      else { return }
      moveWidget(source, to: destination)
    }
  }

  private func insert(_ kind: DashboardWidgetKind, column: Int, slot: Int) -> Bool {
    if columns.isEmpty && column == 0 && slot == 0 { columns.append(DashboardColumn()) }
    guard columns.indices.contains(column), (0...columns[column].widgets.count).contains(slot)
    else { return false }
    columns[column].widgets.insert(newDashboardWidget(kind), at: slot)
    layout = UUID()
    select(DashboardPosition(column: column, widget: slot))
    return true
  }

  private func draft(id: String, name: String) -> Dashboard {
    Dashboard(
      id: id, name: name, configuration: row?.configuration ?? [:],
      columns: columns, sourcePath: row?.sourcePath)
  }

  private func loadPreview(_ key: PreviewKey) async {
    guard sameProject, currentPreview == nil else { return }
    let dashboard = draft(id: row?.id ?? "", name: name)
    do {
      try await Task.sleep(for: .milliseconds(150))
      let reports = try await dashboardReports(for: dashboard, model: model, visibility: visibility)
      guard !Task.isCancelled, sameProject, key == previewKey else { return }
      preview = Preview(key: key, reports: reports)
    } catch {
      guard !Task.isCancelled, sameProject, key == previewKey else { return }
      preview = Preview(key: key, error: error.localizedDescription)
    }
  }

  private func save() {
    guard sameProject, validation == nil, !saving, !hidesFinancialValues else { return }
    do {
      let dashboard = draft(
        id: row?.id ?? UUID().uuidString, name: try WorkbenchFormat.validatedName(name))
      var candidate = model.document
      try updateDashboardDraft(dashboard, original: row, in: &candidate)
      error = nil
      if movedLayout {
        validation = LayoutValidation(
          dashboardId: dashboard.id, document: candidate, stamp: DocumentStamp(model))
      } else {
        let expected = DocumentStamp(model)
        let document = candidate
        saving = true
        Task {
          defer { saving = false }
          await finishSave(document, id: dashboard.id, expected: expected)
        }
      }
    } catch { self.error = error.localizedDescription }
  }

  private func validateLayout(_ request: LayoutValidation) async {
    let candidate = request.document
    do {
      try await calculateReport { try validatePortfolioXMLMutation(candidate) }
      guard sameProject, request.stamp == DocumentStamp(model) else {
        throw ViewInputError(
          L10n.text("The portfolio changed while the layout was being checked. Save again."))
      }
      await finishSave(candidate, id: request.dashboardId, expected: request.stamp)
    } catch {
      guard !Task.isCancelled else { return }
      self.error = error.localizedDescription
    }
    if validation?.id == request.id { validation = nil }
  }

  private func finishSave(_ document: PortfolioDocument, id: String, expected: DocumentStamp) async {
    guard sameProject, expected == DocumentStamp(model), !Task.isCancelled else { return }
    if await model.saveDocumentInBackground(
      document, description: movedLayout ? "Dashboard-Layout gespeichert" : "Dashboard gespeichert",
      expected: expected)
    {
      guard sameProject, !Task.isCancelled else { return }
      onSave(id)
      onClose()
    } else {
      guard sameProject, !Task.isCancelled else { return }
      error = model.error
      model.error = nil
    }
  }

  private func removeDashboard() {
    guard sameProject, !saving, validation == nil, !hidesFinancialValues, let row else { return }
    guard model.document.dashboards.first(where: { $0.id == row.id }) == row else {
      error = L10n.text("The dashboard has changed. Open it again.")
      return
    }
    let expected = DocumentStamp(model)
    saving = true
    Task {
      defer { saving = false }
      guard sameProject, expected == DocumentStamp(model) else { return }
      if await model.updateDocumentInBackground("Dashboard gelöscht", {
        $0.dashboards.removeAll { $0.id == row.id }
      }) {
        if sameProject { onClose() }
      } else {
        guard sameProject else { return }
        error = model.error
        model.error = nil
      }
    }
  }
}
