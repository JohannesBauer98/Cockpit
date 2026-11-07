import AppContracts
import AppInterface
import DesignSystem
import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI

package struct PortfolioGroupEditor: View {
  package let original: PortfolioGroup?
  @ObservedObject package var model: FeatureModel
  package let onSave: (String) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var name: String
  @State private var accounts: Set<String>
  @State private var portfolios: Set<String>
  @State private var weights: GroupWeightDraft
  @State private var error: String?
  @State private var deleting = false
  @State private var search = ""
  @State private var filter = GroupMemberFilter.all

  package init(original: PortfolioGroup?, model: FeatureModel, onSave: @escaping (String) -> Void) {
    self.original = original
    self.model = model
    self.onSave = onSave
    _name = State(initialValue: original?.name ?? "")
    _accounts = State(initialValue: Set(original?.accountIds ?? []))
    _portfolios = State(initialValue: Set(original?.portfolioIds ?? []))
    _weights = State(initialValue: GroupWeightDraft(original))
  }

  package var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 14) {
        Image(systemName: "folder")
          .font(.title2).foregroundStyle(WorkbenchStyle.accent)
          .frame(width: 48, height: 48)
          .background(WorkbenchStyle.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 5) {
          Text(
            original == nil ? L10n.text("Create account group") : L10n.text("Edit account group")
          )
          .font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
          if !hidesFinancialValues {
            Text(L10n.text("Select accounts and portfolios to analyze together."))
              .font(.subheadline).foregroundStyle(.secondary)
          }
        }
      }.padding(24)
      if hidesFinancialValues {
        FinancialPrivacyNotice(minHeight: 350)
      } else {
        editorContent
        if let error {
          Label(error, systemImage: "exclamationmark.circle")
            .font(.subheadline).foregroundStyle(WorkbenchStyle.negative)
            .fixedSize(horizontal: false, vertical: true)
            .padding([.horizontal, .bottom], 24)
        }
      }
      Divider()
      footer
    }
    .frame(width: 780)
    .confirmationDialog(
      L10n.text("Delete account group?"), isPresented: $deleting, titleVisibility: .visible
    ) {
      Button(L10n.text("Delete group"), role: .destructive, action: delete)
      Button(L10n.text("Cancel"), role: .cancel) {}
    } message: {
      Text(L10n.text("The accounts, portfolios and their transactions remain in the portfolio."))
    }
  }

  private var selectedTargets: Set<LedgerDetailTarget> {
    Set(accounts.map(LedgerDetailTarget.account) + portfolios.map(LedgerDetailTarget.portfolio))
  }

  private var choices: [GroupMemberChoice] {
    groupMemberChoices(
      in: model.document, visibility: visibility,
      retainingPortfolios: portfolios.union(original?.portfolioIds ?? []),
      selected: selectedTargets, search: search, filter: filter)
  }

  private var editorContent: some View {
    VStack(alignment: .leading, spacing: 18) {
      VStack(alignment: .leading, spacing: 7) {
        Text(L10n.text("Group name")).font(.subheadline.weight(.medium))
        TextField(L10n.text("Group name"), text: $name)
          .textFieldStyle(.roundedBorder).controlSize(.large)
          .accessibilityIdentifier("group.name")
      }
      HStack(spacing: 16) {
        HStack(spacing: 7) {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
          TextField(L10n.text("Search accounts and portfolios"), text: $search)
            .textFieldStyle(.plain).accessibilityIdentifier("group.search")
          if !search.isEmpty {
            Button {
              search = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .accessibilityLabel(L10n.text("Clear search"))
          }
        }
        .padding(9).background(.background, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.quaternary))
        Picker(L10n.text("Member type"), selection: $filter) {
          Text(L10n.text("All")).tag(GroupMemberFilter.all)
          Text(L10n.text("Accounts")).tag(GroupMemberFilter.accounts)
          Text(L10n.text("Portfolios")).tag(GroupMemberFilter.portfolios)
        }.pickerStyle(.segmented).labelsHidden().frame(width: 255)
      }
      memberList
      VStack(alignment: .leading, spacing: 6) {
        Text(
          L10n.text(
            "The weight applies to each account or portfolio and ranges from 0.01 to 100 percent."))
        let sharedIDs = Set(model.document.accounts.map(\.id)).intersection(
          model.document.portfolios.map(\.id))
        if !sharedIDs.isDisjoint(with: accounts.union(portfolios)) {
          Text(
            L10n.text(
              "A selected account or portfolio shares its ID. This group is saved in Vermögen and in SQLite backups. PP XML export is unavailable."
            ))
        }
      }.font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }.padding([.horizontal, .bottom], 24)
  }

  private var memberList: some View {
    VStack(spacing: 0) {
      HStack(spacing: 16) {
        Text(L10n.text("Accounts and portfolios")).frame(maxWidth: .infinity, alignment: .leading)
        Text(L10n.text("Currency")).frame(width: 70, alignment: .leading)
        Text(L10n.text("Weight")).frame(width: 100, alignment: .trailing)
      }
      .font(.caption.weight(.medium)).foregroundStyle(.secondary)
      .padding(.leading, 48).padding(.trailing, 16).padding(.vertical, 11)
      .background(.quaternary.opacity(0.4))
      Divider()
      let rows = choices
      ScrollView {
        if rows.isEmpty {
          VStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.title2)
            Text(L10n.text("No matching accounts or portfolios")).font(.headline)
            Text(L10n.text("Try another search or member type.")).font(.subheadline)
          }.foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 70)
        } else {
          LazyVStack(spacing: 0) {
            ForEach(rows) { row in
              memberRow(row)
              Divider().padding(.leading, 48)
            }
          }
        }
      }.frame(height: 300)
    }
    .background(.background)
    .clipShape(RoundedRectangle(cornerRadius: 10))
    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
  }

  private var footer: some View {
    HStack(spacing: 12) {
      if !hidesFinancialValues {
        VStack(alignment: .leading, spacing: 5) {
          Text(
            L10n.text(
              "%@ accounts · %@ portfolios selected", String(accounts.count),
              String(portfolios.count))
          )
          .font(.subheadline).foregroundStyle(.secondary)
          if original != nil {
            Button(L10n.text("Delete group …"), role: .destructive) { deleting = true }
              .buttonStyle(.borderless).font(.caption)
          }
        }
      }
      Spacer()
      Button(L10n.text("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
      Button(L10n.text("Save changes"), action: save)
        .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
        .disabled(hidesFinancialValues)
        .accessibilityIdentifier("group.save")
    }.controlSize(.large).padding(20)
  }

  private func member(_ id: String, selection: Binding<Set<String>>) -> Binding<Bool> {
    Binding(
      get: { selection.wrappedValue.contains(id) },
      set: { included in
        if included { selection.wrappedValue.insert(id) } else { selection.wrappedValue.remove(id) }
      })
  }

  private func memberRow(_ row: GroupMemberChoice) -> some View {
    let id: String
    let selection: Binding<Set<String>>
    let type: String
    let symbol: String
    switch row.id {
    case .account(let value):
      id = value
      selection = $accounts
      type = L10n.text("Account")
      symbol = "building.columns"
    case .portfolio(let value):
      id = value
      selection = $portfolios
      type = L10n.text("Portfolio")
      symbol = "briefcase"
    }
    let included = selection.wrappedValue.contains(id)
    return HStack(spacing: 16) {
      Toggle(isOn: member(id, selection: selection)) {
        HStack(spacing: 12) {
          Image(systemName: symbol).font(.title3).foregroundStyle(WorkbenchStyle.accent)
            .frame(width: 24).accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 4) {
            Text(assetStatusLabel(row.name, retired: row.retired)).lineLimit(1)
              .help(assetStatusLabel(row.name, retired: row.retired))
            Text(type).font(.caption).foregroundStyle(.secondary)
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }.toggleStyle(.checkbox)
      Text(row.currency ?? "—").font(.subheadline).foregroundStyle(.secondary)
        .frame(width: 70, alignment: .leading)
      HStack(spacing: 5) {
        if included {
          TextField(
            L10n.text("Weight for %@ in percent", row.name),
            text: Binding(get: { weights[row.id] }, set: { weights[row.id] = $0 }),
            prompt: Text("100")
          )
          .textFieldStyle(.roundedBorder).labelsHidden()
          .multilineTextAlignment(.trailing).monospacedDigit()
          Text("%").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
        }
      }.frame(width: 100)
    }
    .padding(.horizontal, 16).frame(height: 58)
    .background(included ? WorkbenchStyle.accent.opacity(0.07) : .clear)
  }

  private func save() {
    guard !hidesFinancialValues else { return }
    let id = original?.id ?? UUID().uuidString.lowercased()
    if model.updateDocument(
      "Kontengruppe gespeichert",
      { document in
        let name = try WorkbenchFormat.validatedName(name)
        guard !accounts.isEmpty || !portfolios.isEmpty else {
          throw ViewInputError(L10n.text("Select at least one account or portfolio."))
        }
        let currentAccounts = document.accounts.filter { accounts.contains($0.id) }.map(\.id)
        let currentPortfolios = document.portfolios.filter { portfolios.contains($0.id) }.map(\.id)
        guard currentAccounts.count == accounts.count, currentPortfolios.count == portfolios.count
        else {
          throw ViewInputError(
            L10n.text("At least one selected account or portfolio is missing."))
        }
        var groups = document.portfolioGroups ?? []
        if let original, !groups.contains(original) {
          throw ViewInputError(L10n.text("This account group has changed."))
        }
        var row = original ?? PortfolioGroup(id: id, name: name, portfolioIds: [], accountIds: [])
        row.name = name
        if Set(row.portfolioIds) != portfolios { row.portfolioIds = currentPortfolios }
        if Set(row.accountIds) != accounts { row.accountIds = currentAccounts }
        try weights.apply(to: &row, in: document)
        upsert(row, in: &groups)
        document.portfolioGroups = groups
      })
    {
      onSave(id)
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }

  private func delete() {
    guard let original else { return }
    if model.updateDocument(
      "Kontengruppe gelöscht",
      { document in
        guard var groups = document.portfolioGroups,
          let index = groups.firstIndex(of: original)
        else {
          throw ViewInputError(L10n.text("This account group has changed."))
        }
        try validatePortfolioGroupRemoval(original.id, from: document)
        groups.remove(at: index)
        document.portfolioGroups = groups
      })
    {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}
