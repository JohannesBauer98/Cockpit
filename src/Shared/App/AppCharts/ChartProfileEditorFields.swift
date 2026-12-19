import AppContracts
import AppPresentation
import Foundation
import PortfolioCore
import SwiftUI

/// Shared controls and draft operations. Each platform owns its surrounding task and save.
package struct ChartProfileEditorFields: View {
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.dynamicTypeSize) private var typeSize
  @Binding private var profiles: [ChartProfile]
  @Binding private var set: ChartProfileSet
  @Binding private var selected: String
  @Binding private var error: String?
  private let stamp: DocumentStamp
  private let request: ReportAnalysisRequest
  private let dashboardDraftProfileIDs: Set<String>
  private var document: PortfolioDocument { request.document }
  @State private var showingSeries = false
  @State private var deleting: ChartProfile?
  @State private var dragSession = UUID()

  private enum RowIdentity: Hashable {
    case series(String)
    case imported(Int)
  }

  private struct SeriesEntry: Identifiable {
    let id: RowIdentity
    let offset: Int
    let row: ChartProfileSeries
  }

  package init(
    profiles: Binding<[ChartProfile]>, set: Binding<ChartProfileSet>, selected: Binding<String>,
    error: Binding<String?>, stamp: DocumentStamp, request: ReportAnalysisRequest,
    dashboardDraftProfileIDs: Set<String> = []
  ) {
    _profiles = profiles
    _set = set
    _selected = selected
    _error = error
    self.stamp = stamp
    self.request = request
    self.dashboardDraftProfileIDs = dashboardDraftProfileIDs
  }

  private var availableProfiles: [ChartProfile] { profiles.filter { $0.set == set } }

  private var selectedIndex: Int? {
    profiles.firstIndex { $0.set == set && $0.id == selected }
      ?? profiles.firstIndex { $0.set == set }
  }

  private var selectedID: String { selectedIndex.map { profiles[$0].id } ?? "" }

  package var body: some View {
    Group {
      #if os(macOS)
        HStack(spacing: 0) {
          ScrollView { navigation.padding(16) }
            .frame(width: 218)
            .background(WorkbenchStyle.background)
          Divider()
          ScrollView { editor.padding(20).frame(maxWidth: .infinity, alignment: .leading) }
        }
      #else
        VStack(alignment: .leading, spacing: 16) {
          navigation
            .padding(12)
            .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: 12))
          editor
        }
      #endif
    }
    .alert(L10n.text("Delete Chart Profile?"), isPresented: deletionRequested, presenting: deleting) {
      profile in
      Button(L10n.text("Cancel"), role: .cancel) {}
      Button(L10n.text("Delete"), role: .destructive) { remove(profile) }
    } message: { profile in
      Text(L10n.text("“%@” will be removed when you save.", profile.name))
    }
    .onChange(of: selectedID) { _, _ in
      showingSeries = false
      error = nil
    }
  }

  private var navigation: some View {
    #if os(iOS)
    let spacing: CGFloat = 8
    #else
    let spacing: CGFloat = 12
    #endif
    return VStack(alignment: .leading, spacing: spacing) {
      if typeSize.isAccessibilitySize {
        chartTypePicker.pickerStyle(.menu)
      } else {
        chartTypePicker.pickerStyle(.segmented).labelsHidden()
          #if os(iOS)
          .controlSize(.small)
          #endif
      }
      #if os(macOS)
        Text(L10n.text("Profiles")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
          .accessibilityAddTraits(.isHeader)
        if !availableProfiles.isEmpty {
          VStack(spacing: 3) {
            ForEach(availableProfiles) { profile in
              let title = choiceTitle(profile)
              Button { selected = profile.id } label: {
                HStack(spacing: 8) {
                  Image(systemName: "chart.xyaxis.line").foregroundStyle(WorkbenchStyle.teal)
                  Text(title).fontWeight(selectedID == profile.id ? .semibold : .regular)
                    .lineLimit(2)
                  Spacer(minLength: 0)
                }
                .padding(.horizontal, 9).padding(.vertical, 7)
                .contentShape(Rectangle())
                .background(
                  WorkbenchStyle.teal.opacity(selectedID == profile.id ? 0.14 : 0),
                  in: RoundedRectangle(cornerRadius: 7))
              }
              .buttonStyle(.plain)
              .help(title)
              .accessibilityAddTraits(selectedID == profile.id ? .isSelected : [])
            }
          }
        }
      #else
        if !availableProfiles.isEmpty {
          Picker(L10n.text("Profile"), selection: Binding(get: { selectedID }, set: { selected = $0 })) {
            ForEach(availableProfiles) { Text(choiceTitle($0)).tag($0.id) }
          }.pickerStyle(.menu)
        }
      #endif
      Button(action: create) { Label(L10n.text("New Profile"), systemImage: "plus") }
        .buttonStyle(.bordered)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var chartTypePicker: some View {
    Picker(L10n.text("Chart Type"), selection: $set) {
      ForEach(ChartProfileSet.allCases, id: \.self) { Text($0.title).tag($0) }
    }
  }

  private var editor: some View {
    VStack(alignment: .leading, spacing: 16) {
      if let index = selectedIndex {
        let profile = profiles[index]
        let editable = ChartProfileDraft.isEditable(profile, in: document)
        let rows = chartProfileSeries(ChartProfileDraft.withDefaults(profile))
        let options = ChartProfileDraft.options(profile.set, in: document)
        profileHeader(profile, editable: editable)
        ChartProfilePreview(profile: profile, stamp: stamp, request: request) { colors in
          seriesList(profile, rows: rows, options: options, colors: colors, editable: editable)
        }
      } else {
        EmptyPanel(
          L10n.text("No custom profiles are saved for this chart type."),
          L10n.text("Create a profile to choose which series appear in the chart."),
          symbol: "chart.xyaxis.line")
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func profileHeader(_ profile: ChartProfile, editable: Bool) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(L10n.text("Profile Name")).font(.subheadline.weight(.semibold))
        .accessibilityHidden(editable)
      if editable {
        HStack(spacing: 8) {
          TextField(L10n.text("Profile Name"), text: nameBinding(for: profile))
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel(L10n.text("Profile Name"))
            #if os(iOS)
            .submitLabel(.done)
            #endif
          actionsMenu(L10n.text("Actions for %@", profile.name)) {
            Button(L10n.text("Duplicate", key: "dashboard.duplicate")) { duplicate(profile) }
            Button(L10n.text("Delete …"), role: .destructive) { deleting = profile }
          }
        }
      } else {
        Text(profile.name)
        Label(
          L10n.text("This profile contains protected imported series, styles or metadata."),
          systemImage: "lock")
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private func seriesList(
    _ profile: ChartProfile, rows: [ChartProfileSeries], options: [ChartProfileOption],
    colors: [String: Color], editable: Bool
  ) -> some View {
    let existing = Set(rows.map(\.id))
    let offered = options.filter {
      !existing.contains($0.id)
        && (profile.set != .performance || visibility.includes(retired: $0.retired))
    }
    let titles = Dictionary(options.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
    let entries = rows.enumerated().map { offset, row in
      SeriesEntry(id: editable ? .series(row.id) : .imported(offset), offset: offset, row: row)
    }
    return VStack(alignment: .leading, spacing: 8) {
      let header = typeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        : AnyLayout(HStackLayout(spacing: 8))
      header {
        seriesHeading.frame(maxWidth: .infinity, alignment: .leading)
        if editable { addSeriesButton(profile, options: offered) }
      }
      if profile.seriesWire.isEmpty {
        Text(L10n.text("This profile uses the default series."))
          .font(.caption).foregroundStyle(.secondary)
      }
      VStack(spacing: 0) {
        ForEach(entries) { entry in
          if entry.offset != 0 { Divider() }
          seriesRow(
            entry.row, offset: entry.offset, rows: rows, title: titles[entry.row.id],
            color: colors[entry.row.id], profile: profile, editable: editable)
        }
      }
      .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: 10))
      .overlay {
        RoundedRectangle(cornerRadius: 10).strokeBorder(WorkbenchStyle.panelBorder.opacity(0.5))
          .allowsHitTesting(false)
      }
      if editable && rows.count == 1 && rows.first?.visible != nil {
        Text(L10n.text("Hide the last series to keep the chart empty."))
          .font(.caption).foregroundStyle(.secondary)
      }
      if editable && rows.contains(where: { $0.visible == nil }) {
        Text(L10n.text("Older series without a visibility field retain their existing display."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private var seriesHeading: some View {
    Text(L10n.text("Chart Series")).font(.headline).accessibilityAddTraits(.isHeader)
  }

  private func addSeriesButton(_ profile: ChartProfile, options: [ChartProfileOption]) -> some View {
    Button {
      showingSeries = true
    } label: {
      Label(L10n.text("Add Series"), systemImage: "plus")
    }
    .buttonStyle(.bordered)
    .popover(isPresented: $showingSeries) {
      ChartProfileSeriesPicker(options: options, searchable: profile.set.isReturn) { option in
        change(profile.id) { try ChartProfileDraft.add(option.id, to: &$0, in: document) }
        showingSeries = false
      }
    }
  }

  private func seriesRow(
    _ row: ChartProfileSeries, offset: Int, rows: [ChartProfileSeries], title: String?, color: Color?,
    profile: ChartProfile, editable: Bool
  ) -> some View {
    let label = title ?? (row.id.isEmpty ? L10n.text("Imported Series") : row.id)
    let visible = DashboardProfileStyle(row, isReturn: profile.set.isReturn).isVisible
    let rowContent = HStack(spacing: 8) {
      #if os(macOS)
        if editable && rows.count > 1 {
          Image(systemName: "line.3.horizontal")
            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            .frame(width: 16, height: 26)
            .contentShape(Rectangle())
            .draggable(dragToken(profile.id, row.id))
            .accessibilityHidden(true)
        }
      #endif
      Circle().fill(color ?? Color.secondary.opacity(0.35)).frame(width: 8, height: 8)
        .accessibilityHidden(true)
      Text(label).font(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
        .help(label)
      Spacer(minLength: 0)
      if editable, let current = row.visible {
        Toggle(
          label,
          isOn: Binding(
            get: { current },
            set: { value in
              change(profile.id) {
                try ChartProfileDraft.setVisibility(value, at: offset, in: &$0, document: document)
              }
            }))
          .labelsHidden().toggleStyle(.switch).controlSize(seriesControlSize)
          .accessibilityLabel(label)
      } else {
        Image(systemName: visible ? "eye" : "eye.slash")
          .foregroundStyle(.secondary)
          .accessibilityLabel(visible ? L10n.text("Visible") : L10n.text("Hidden"))
      }
      if editable {
        actionsMenu(L10n.text("Actions for %@", label)) {
          moveButton(profile.id, offset: offset, direction: -1, enabled: offset > 0)
          moveButton(profile.id, offset: offset, direction: 1, enabled: offset < rows.count - 1)
          Button(L10n.text("Remove Series %@", label), role: .destructive) {
            change(profile.id) { try ChartProfileDraft.remove(offset, from: &$0, in: document) }
          }
          .disabled(rows.count == 1)
        }
      }
    }
    .padding(.horizontal, 10).padding(.vertical, 3)
    .contentShape(Rectangle())

    #if os(macOS)
      return rowContent.modifier(ChartProfileSeriesDropTarget(enabled: editable && rows.count > 1) {
        token in
        guard let source = rows.firstIndex(where: { dragToken(profile.id, $0.id) == token }),
          source != offset else { return false }
        move(profile.id, offset: source, direction: offset - source)
        return true
      })
    #else
      return rowContent
    #endif
  }

  private var seriesControlSize: ControlSize {
    #if os(iOS)
      .regular
    #else
      .small
    #endif
  }

  private func dragToken(_ profile: String, _ series: String) -> String {
    "\(dragSession.uuidString):\(profile):\(series)"
  }

  private func actionsMenu<Actions: View>(
    _ title: String, @ViewBuilder actions: () -> Actions
  ) -> some View {
    Menu {
      actions()
    } label: {
      Image(systemName: "ellipsis")
        .font(.body.weight(.semibold))
        #if os(iOS)
          .frame(width: 44, height: 44)
        #else
          .frame(width: 25, height: 25)
        #endif
        .contentShape(Rectangle())
    }
    #if os(macOS)
      .menuIndicator(.hidden)
    #endif
      .buttonStyle(.borderless)
      .foregroundStyle(WorkbenchStyle.teal)
      .accessibilityLabel(title).help(title)
  }

  private func moveButton(_ id: String, offset: Int, direction: Int, enabled: Bool) -> some View {
    Button {
      move(id, offset: offset, direction: direction)
    } label: {
      Label(
        direction < 0 ? L10n.text("Move series up") : L10n.text("Move series down"),
        systemImage: direction < 0 ? "arrow.up" : "arrow.down")
    }
    .disabled(!enabled)
  }

  private func move(_ id: String, offset: Int, direction: Int) {
    change(id) { try ChartProfileDraft.move(offset, offset: direction, in: &$0, document: document) }
  }

  private func choiceTitle(_ profile: ChartProfile) -> String {
    profile.name.isEmpty ? L10n.text("Untitled Profile") : profileChoiceTitle(profile, among: availableProfiles)
  }

  private func nameBinding(for profile: ChartProfile) -> Binding<String> {
    Binding(
      get: { profiles.first { $0.id == profile.id }?.name ?? profile.name },
      set: { value in change(profile.id) { $0.name = value } })
  }

  private var deletionRequested: Binding<Bool> {
    Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
  }

  private func suggestedName(_ base: String) -> String {
    let names = Set(availableProfiles.map(\.name))
    var name = base
    var number = 2
    while names.contains(name) {
      name = "\(base) \(number)"
      number += 1
    }
    return name
  }

  private func create() {
    let profile = ChartProfileDraft.create(set, name: suggestedName(L10n.text("New Profile")))
    profiles.append(profile)
    selected = profile.id
  }

  private func duplicate(_ profile: ChartProfile) {
    do {
      let copy = try ChartProfileDraft.duplicate(
        profile, name: suggestedName(L10n.text("%@ – Copy", profile.name)), in: document)
      profiles.append(copy)
      selected = copy.id
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func remove(_ profile: ChartProfile) {
    guard !dashboardDraftProfileIDs.contains(profile.id) else {
      error = L10n.text("This profile is selected in the dashboard you are editing.")
      return
    }
    do {
      try ChartProfileDraft.validateRemoval(profile, in: document)
      profiles.removeAll { $0.id == profile.id }
      selected = ""
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func change(_ id: String, _ operation: (inout ChartProfile) throws -> Void) {
    guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
    do {
      try operation(&profiles[index])
      error = nil
    } catch {
      self.error = error.localizedDescription
    }
  }
}

#if os(macOS)
private struct ChartProfileSeriesDropTarget: ViewModifier {
  let enabled: Bool
  let move: (String) -> Bool
  @State private var targeted = false

  func body(content: Content) -> some View {
    if enabled {
      content
        .background(WorkbenchStyle.teal.opacity(targeted ? 0.13 : 0))
        .dropDestination(for: String.self) { tokens, _ in
          tokens.count == 1 && tokens.first.map(move) == true
        } isTargeted: { targeted = $0 }
    } else {
      content
    }
  }
}
#endif

private struct ChartProfileSeriesPicker: View {
  @Environment(\.dismiss) private var dismiss
  @State private var search = ""
  let options: [ChartProfileOption]
  let searchable: Bool
  let add: (ChartProfileOption) -> Void

  var body: some View {
    let matches = options.filter { $0.matches(search) }
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        let cancel = Button(L10n.text("Cancel"), role: .cancel) { dismiss() }
          .keyboardShortcut(.cancelAction)
        #if os(iOS)
        cancel.buttonStyle(DialogActionButtonStyle())
        #endif
        Text(L10n.text("Add Series")).font(.headline).accessibilityAddTraits(.isHeader)
        Spacer(minLength: 8)
        #if os(macOS)
        cancel
        #endif
      }
      if searchable && !options.isEmpty {
        TextField(L10n.text("Search Benchmarks"), text: $search)
          .textFieldStyle(.roundedBorder)
      }
      if matches.isEmpty {
        Text(options.isEmpty ? L10n.text("All available series have been added.") : L10n.text("No Results"))
          .font(.subheadline).foregroundStyle(.secondary)
      } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 4) {
            ForEach(matches) { option in
              Button { add(option) } label: {
                HStack {
                  Text(option.title).fixedSize(horizontal: false, vertical: true)
                  Spacer(minLength: 4)
                  Image(systemName: "plus").foregroundStyle(WorkbenchStyle.teal)
                }
                .padding(.vertical, 7).padding(.horizontal, 5)
                .frame(minHeight: rowHeight)
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              Divider()
            }
          }
        }
        #if os(macOS)
          .frame(height: 205)
        #endif
      }
    }
    .padding(16)
    #if os(macOS)
      .frame(width: 345)
    #endif
  }

  private var rowHeight: CGFloat {
    #if os(iOS)
      44
    #else
      27
    #endif
  }
}
