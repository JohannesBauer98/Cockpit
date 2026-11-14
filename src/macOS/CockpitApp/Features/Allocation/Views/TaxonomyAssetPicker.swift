import AppContracts
import DesktopComponents
import SwiftUI

/// Chooses existing vehicles. Nothing is added to the category until confirmation.
package struct TaxonomyAssetPicker: View {
  package let list: TaxonomyAssignmentList
  @Binding private var visibility: AssetVisibility
  package let categoryName: String
  package let assign: ([String]) -> Void
  package let cancel: () -> Void
  @State private var search = ""
  @State private var type: TaxonomyAssignmentList.AssetType = .all
  @State private var selection: Set<String> = []
  @FocusState private var searchFocused: Bool

  package init(
    list: TaxonomyAssignmentList, visibility: Binding<AssetVisibility>, categoryName: String,
    assign: @escaping ([String]) -> Void, cancel: @escaping () -> Void
  ) {
    self.list = list
    _visibility = visibility
    self.categoryName = categoryName
    self.assign = assign
    self.cancel = cancel
  }

  private var selectedIDs: [String] {
    list.options.filter { selection.contains($0.id) }.map(\.id)
  }

  package var body: some View {
    let options = list.matchingOptions(search: search, type: type)
    SelectionPopover(
      title: L10n.text("Assign Security or Account"),
      emptyMessage: options.isEmpty ? L10n.text("No matching securities or accounts") : nil
    ) {
      TextField(L10n.text("Search securities or accounts …"), text: $search)
        .focused($searchFocused)
        .accessibilityIdentifier("classification.assetSearch")
    } filters: {
      Picker(L10n.text("Status"), selection: $visibility) {
        Text(L10n.text("Active")).tag(AssetVisibility.active)
        Text(L10n.text("Inactive")).tag(AssetVisibility.inactive)
        Text(L10n.text("All")).tag(AssetVisibility.all)
      }
      .pickerStyle(.segmented)
      .accessibilityIdentifier("classification.pickerStatus")
      Picker(L10n.text("Type"), selection: $type) {
        Text(L10n.text("All")).tag(TaxonomyAssignmentList.AssetType.all)
        Text(L10n.text("Securities")).tag(TaxonomyAssignmentList.AssetType.securities)
        Text(L10n.text("Accounts")).tag(TaxonomyAssignmentList.AssetType.accounts)
      }
      .pickerStyle(.segmented)
      .accessibilityIdentifier("classification.assetType")
    } rows: {
      assetGroup(options.filter { $0.kind == .security }, title: L10n.text("Securities"))
      assetGroup(options.filter { $0.kind == .account }, title: L10n.text("Accounts"))
    } footer: {
      Divider()
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          Text(L10n.text("%@ selected", String(selectedIDs.count)))
            .font(.subheadline.weight(.medium))
          Text(L10n.text("Assign to: %@", categoryName))
            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
        Spacer(minLength: 0)
        Button(L10n.text("Cancel"), role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
        Button(L10n.text("Assign Selection")) { assign(selectedIDs) }
          .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
          .disabled(selectedIDs.isEmpty)
          .accessibilityIdentifier("classification.assign")
      }
    }
    .onAppear { searchFocused = true }
    .onChange(of: list.options.map(\.id)) { _, ids in
      selection.formIntersection(Set(ids))
    }
  }

  @ViewBuilder private func assetGroup(_ assets: [TaxonomyAssignmentList.Asset], title: String)
    -> some View
  {
    if !assets.isEmpty {
      SelectionGroupHeading(title)
      ForEach(assets) { asset in
        let kind = L10n.text(asset.kind == .security ? "Security" : "Account")
        let detail = asset.searchDetail.isEmpty ? kind : L10n.text("%@ · %@", kind, asset.searchDetail)
        SelectionOptionRow(title: asset.name, detail: detail,
          symbol: asset.kind == .security ? "chart.line.uptrend.xyaxis" : "building.columns",
          selected: selection.contains(asset.id), multiple: true, action: {
            if selection.contains(asset.id) { selection.remove(asset.id) }
            else { selection.insert(asset.id) }
          }) {
            TaxonomyAssetStatusBadge(asset: asset)
          }
          .accessibilityIdentifier("classification.asset.\(asset.id)")
      }
    }
  }
}

struct TaxonomyAssetStatusBadge: View {
  let asset: TaxonomyAssignmentList.Asset

  var body: some View {
    let inactive = asset.retired == true
    Label(L10n.text(inactive ? "Inactive" : "Active"),
      systemImage: inactive ? "circle" : "circle.fill")
      .font(.caption)
      .foregroundStyle(inactive ? Color.secondary : WorkbenchStyle.teal)
      .padding(.horizontal, 8).padding(.vertical, 4)
      .background((inactive ? Color.secondary : WorkbenchStyle.teal).opacity(0.09), in: Capsule())
      .fixedSize()
  }
}
