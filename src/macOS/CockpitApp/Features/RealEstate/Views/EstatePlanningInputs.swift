import AppContracts
import AppPresentation
import DesignSystem
import PortfolioCore
import SwiftUI

struct EstatePlanningInputs<PropertyPicker: View>: View {
  let property: RealEstateProperty
  let document: PortfolioDocument
  let stamp: DocumentStamp
  let day: String
  let projection: RealEstateProjection?
  let loading: Bool
  let initialSection: EstateInputSection
  let save: (RealEstateProperty, DocumentStamp) async throws -> Bool
  @ViewBuilder var propertyPicker: () -> PropertyPicker

  @State private var section = EstateInputSection.acquisition
  @State private var drafts: [EstateInputSection: EstateSetupDraft] = [:]
  @State private var compact = false
  @State private var saving = false
  @State private var error: String?
  @State private var feedback: String?
  @Environment(\.hidesFinancialValues) private var hidden

  var body: some View {
    Group {
      if hidden {
        FinancialPrivacyNotice()
      } else if let current = drafts[section] {
        let draft = Binding<EstateSetupDraft>(get: { drafts[current.section] ?? current }, set: { drafts[current.section] = $0 })
        if compact {
          VStack(alignment: .leading, spacing: 12) {
            Picker(L10n.text("Planning inputs"), selection: selection) {
              ForEach(EstateInputSection.allCases, id: \.self) { item in
                Text(L10n.text("%@ · %@", item.title, status(item).title)).tag(item)
              }
            }.disabled(saving)
            progress
            editor(draft)
          }
        } else {
          HStack(alignment: .top, spacing: 18) {
            navigation.frame(width: 177)
            editor(draft)
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .onGeometryChange(for: Bool.self) { $0.size.width < 790 } action: { compact = $0 }
    .onAppear {
      if drafts.isEmpty {
        section = initialSection
        refresh()
      }
    }
    .onChange(of: stamp) { _, _ in refresh() }
    .onChange(of: day) { _, _ in refresh() }
  }

  private func refresh() {
    for item in EstateInputSection.allCases where drafts[item]?.isDirty != true {
      let selection = drafts[item]?.selectedID
      var fresh = EstateSetupDraft(item, property: property, day: day)
      if fresh.rows.contains(where: { $0.id == selection }) { fresh.selectedID = selection }
      drafts[item] = fresh
    }
  }

  private var selection: Binding<EstateInputSection> {
    Binding(get: { section }, set: { section = $0; error = nil; feedback = nil })
  }

  private func status(_ item: EstateInputSection) -> EstateInputSection.Status {
    if drafts[item]?.isDirty == true { return .partial }
    return item.status(in: property, day: day)
  }

  private var navigation: some View {
    Panel {
      VStack(alignment: .leading, spacing: 4) {
        Text(L10n.text("Inputs")).font(.headline).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
        ForEach(EstateInputSection.allCases, id: \.self) { item in
          Button {
            selection.wrappedValue = item
          } label: {
            HStack(spacing: 7) {
              Image(systemName: item.symbol).frame(width: 17).foregroundStyle(WorkbenchStyle.teal)
              Text(item.title).fixedSize(horizontal: false, vertical: true)
              Spacer(minLength: 2)
              Image(systemName: status(item).symbol).font(.caption).foregroundStyle(.secondary)
            }
            .font(.subheadline.weight(section == item ? .semibold : .regular))
            .padding(.horizontal, 6).padding(.vertical, 8)
            .background(WorkbenchStyle.teal.opacity(section == item ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain).disabled(saving)
          .accessibilityLabel(item.title).accessibilityValue(status(item).title)
          .accessibilityAddTraits(section == item ? .isSelected : [])
          .help(status(item).title)
        }
        Divider().padding(.vertical, 5)
        progress
      }.padding(11)
    }
  }

  private var progress: some View {
    let applicable = EstateInputSection.allCases.filter { status($0) != .notRequired }
    let count = applicable.filter { status($0) == .recorded }.count
    let label = L10n.text("%ld of %ld recorded", count, applicable.count)
    return VStack(alignment: .leading, spacing: 6) {
      Text(label).font(.caption).foregroundStyle(.secondary)
      ProgressView(value: Double(count), total: Double(applicable.count)).tint(WorkbenchStyle.teal)
        .accessibilityLabel(L10n.text("Setup checklist")).accessibilityValue(label)
    }
  }

  private func editor(_ draft: Binding<EstateSetupDraft>) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      propertyPicker().disabled(saving)
      Text(section.editorTitle).font(.system(size: 29, weight: .semibold)).tracking(-0.6)
        .accessibilityAddTraits(.isHeader)
      WorkbenchColumns(minimumPrimaryWidth: 347, secondaryWidth: 235, spacing: 12) {
        EstateSetupFields(draft: draft, property: property, day: day).id(section)
        EstateSetupPreview(draft: draft.wrappedValue, property: property, document: document, day: day,
          projection: projection, loading: loading)
      }
      Divider()
      ViewThatFits(in: .horizontal) {
        HStack { message; Spacer(minLength: 12); actions }
        VStack(alignment: .leading, spacing: 8) { message; actions }
      }
      if let row = draft.wrappedValue.scheduleInput, let preset = row.workbookDepreciation,
        let firstYear = Int((property.acquisitionDate ?? row.day).prefix(4)) {
        EstateDepreciationSchedule(entry: row, preset: preset, firstYear: firstYear, currency: property.currency)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .disabled(saving)
    .onChange(of: draft.wrappedValue.rows) { _, _ in
      if draft.wrappedValue.isDirty { error = nil; feedback = nil }
    }
  }

  @ViewBuilder private var message: some View {
    if let error {
      Label(error, systemImage: "exclamationmark.circle").foregroundStyle(WorkbenchStyle.negative)
    } else if saving {
      ProgressView(L10n.text("Saving…")).controlSize(.small)
    } else {
      Text(feedback ?? (drafts[section]?.isDirty == true ? L10n.text("Unsaved changes") : status(section).title))
        .font(.subheadline).foregroundStyle(.secondary)
    }
  }

  private var actions: some View {
    HStack {
      Button(L10n.text("Reset")) {
        drafts[section] = EstateSetupDraft(section, property: property, day: day)
        error = nil
        feedback = nil
      }
      Button(section == .construction ? L10n.text("Apply construction phases") : L10n.text("Apply and continue")) {
        Task { await apply() }
      }.estatePrimaryActionStyle()
    }
  }

  private func apply() async {
    guard !saving, !hidden, let draft = drafts[section] else { return }
    saving = true
    defer { saving = false }
    error = nil
    do {
      let optional = !draft.isDirty && section.status(in: property, day: day) == .notRequired
      let updated = optional ? property : try draft.applying(to: property, document: document, day: day)
      if updated != property {
        guard try await save(updated, stamp) else { throw EstateInputError(L10n.text("Could not save the property.")) }
      }
      drafts[section] = EstateSetupDraft(section, property: updated, day: day)
      if section.status(in: updated, day: day) == .partial {
        feedback = L10n.text("Progress saved. This section still needs input.")
      } else {
        let previous = section
        if let index = EstateInputSection.allCases.firstIndex(of: section),
          index + 1 < EstateInputSection.allCases.count {
          section = EstateInputSection.allCases[index + 1]
        }
        feedback = optional ? L10n.text("Not required") : L10n.text("%@ saved", previous.title)
      }
    } catch { self.error = error.localizedDescription }
  }
}

extension EstateInputSection.Status {
  var title: String {
    switch self {
    case .open: L10n.text("Not started")
    case .partial: L10n.text("Needs input")
    case .recorded: L10n.text("Recorded")
    case .notRequired: L10n.text("Not required")
    }
  }

  var symbol: String {
    switch self {
    case .open: "circle"
    case .partial: "circle.lefthalf.filled"
    case .recorded: "checkmark.circle.fill"
    case .notRequired: "minus.circle"
    }
  }
}
