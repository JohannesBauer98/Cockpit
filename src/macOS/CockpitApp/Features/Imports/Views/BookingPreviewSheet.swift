import AppSession
import AppContracts
import AppInterface
import AppKit
import DesktopComponents
import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI
import UniformTypeIdentifiers

package struct BookingPreviewSheet: View {
  package let preview: BookingPreview
  @ObservedObject package var model: FeatureModel
  package let onCommit: () -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var include: Set<String> = []
  @State private var error: String?

  private var count: Int {
    preview.source.transactions.count - preview.duplicates.count + include.count
  }

  package var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      PanelTitle(
        L10n.text("Import preview"),
        L10n.text(
          "%@ · %@ transactions · %@ new securities", preview.source.source,
          String(preview.source.transactions.count), String(preview.source.securities.count))
      )
      if !preview.duplicates.isEmpty {
        Text(
          L10n.text(
            "%@ potential duplicates are deselected. Linked transactions are selected together.",
            String(preview.duplicates.count))
        ).font(.caption).foregroundStyle(.secondary)
      }
      DataWarnings(title: L10n.text("Import errors"), messages: preview.source.errors)
      DataWarnings(title: L10n.text("Import notes"), messages: preview.source.warnings)
      if let error { Text(error).foregroundStyle(WorkbenchStyle.negative).font(.subheadline) }
      if preview.document != DocumentStamp(model) {
        Label(
          L10n.text("The portfolio has changed since the preview. Create a new preview."),
          systemImage: "exclamationmark.circle"
        ).font(.subheadline).foregroundStyle(WorkbenchStyle.negative)
      }
      if !preview.source.transactions.isEmpty { table }
      Divider()
      HStack(spacing: 8) {
        Text(L10n.text("%@ transactions to import", String(count))).font(.subheadline)
          .foregroundStyle(.secondary)
        Spacer()
        Button(L10n.text("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(L10n.text("Import transactions", key: "import.applyTransactions"), action: save)
          .keyboardShortcut(.defaultAction).buttonStyle(
            .borderedProminent
          )
          .disabled(
            count == 0 || !preview.source.errors.isEmpty || preview.document != DocumentStamp(model)
          )
      }
    }.padding(WorkbenchStyle.panelInset).frame(width: 760)
  }

  private var table: some View {
    let labels = BookingImportLabels(model.document, newSecurities: preview.source.securities)
    return SortableTable(preview.source.transactions) { sort in
      TableColumn(L10n.text("Date"), sortUsing: sort.text("date", { $0.date })) { row in
        Text(WorkbenchFormat.dayLabel(row.date))
      }.width(min: 75)
      TableColumn(L10n.text("Type"), sortUsing: sort.text("type", { bookingLabel($0.type) })) {
        row in Text(bookingLabel(row.type))
      }.width(min: 77)
      TableColumn(
        L10n.text("Account / Portfolio"), sortUsing: sort.text("owner", { labels.owner($0) })
      ) { row in
        let owner = labels.owner(row)
        Text(owner).lineLimit(1).truncationMode(.middle).help(owner)
      }.width(min: 85, ideal: 145)
      TableColumn(
        L10n.text("Security"), sortUsing: sort.text("security", { labels.security($0.securityId) })
      ) { row in
        Text(labels.security(row.securityId)).lineLimit(1)
      }.width(min: 100)
      TableColumn(L10n.text("Amount"), sortUsing: sort.decimal("amount", { $0.amount })) { row in
        Text(WorkbenchFormat.money(row.amount, row.currency)).monospacedDigit()
      }.width(min: 78)
      TableColumn(
        L10n.text("Import"),
        sortUsing: sort.text(
          "import",
          { preview.duplicates.contains($0.id) ? L10n.text("Duplicate") : L10n.text("New") })
      ) { row in
        if preview.duplicates.contains(row.id) {
          Toggle(
            L10n.text("Duplicate"),
            isOn: Binding(
              get: { include.contains(row.id) },
              set: { selected in
                let group = Set(
                  preview.source.transactions.filter {
                    $0.id == row.id
                      || (row.crossEntryId != nil && row.crossEntryId == $0.crossEntryId)
                  }.map(\.id))
                if selected {
                  include.formUnion(group.intersection(preview.duplicates))
                } else {
                  include.subtract(group)
                }
              })
          ).toggleStyle(.checkbox)
        } else {
          Text(L10n.text("New")).foregroundStyle(WorkbenchStyle.teal)
        }
      }.width(min: 82, ideal: 100)
    }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(
      height: tableHeight(preview.source.transactions.count, maxHeight: 290))
  }

  private func save() {
    if model.commitImport(
      preview.source, includingDuplicates: include, expectedRevision: preview.document.revision,
      expectedIdentity: preview.document.identity)
    {
      onCommit()
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }

  package init(
    preview: BookingPreview, model: FeatureModel, onCommit: @escaping () -> Void
  ) {
    self.preview = preview
    self.model = model
    self.onCommit = onCommit
  }
}
