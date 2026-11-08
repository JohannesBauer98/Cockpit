import AppContracts
import DesignSystem
import SwiftUI

/// An explanatory preview, deliberately disconnected from import selection and commit operations.
private struct WalkthroughImportRow: Identifiable {
  let id: Int
  var duplicate: Bool { id == 1 }
}

struct WalkthroughImportPreview: View {
  private let rows = [WalkthroughImportRow(id: 0), WalkthroughImportRow(id: 1)]

  var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 14) {
        PanelTitle(L10n.text("PDF import preview"),
          L10n.text("Review the statements and select the files to import."))
        HStack {
          Label("sample-statement.pdf", systemImage: "doc.text")
          Spacer()
          Text(L10n.text("Preview only")).foregroundStyle(WorkbenchStyle.teal)
        }.font(.subheadline)
        Table(rows) {
          TableColumn(L10n.text("Selection")) { row in
            Image(systemName: row.duplicate ? "square" : "checkmark.square.fill")
              .foregroundStyle(row.duplicate ? Color.secondary : WorkbenchStyle.teal)
              .accessibilityLabel(row.duplicate ? L10n.text("Deselected") : L10n.text("Selected"))
          }.width(65)
          TableColumn(L10n.text("Date")) { _ in Text(WorkbenchFormat.dayLabel("2025-06-30")) }
            .width(min: 80, ideal: 90)
          TableColumn(L10n.text("Security")) { _ in Text(L10n.text("Example Equity Fund")) }
            .width(min: 140)
          TableColumn(L10n.text("Account / Portfolio")) { _ in Text(L10n.text("Example Portfolio")) }
            .width(min: 130)
          TableColumn(L10n.text("Amount")) { _ in
            Text(WorkbenchFormat.money("125", "EUR")).monospacedDigit()
          }.width(min: 80, ideal: 90)
          TableColumn(L10n.text("Import")) { row in
            Text(row.duplicate ? L10n.text("Duplicate") : L10n.text("New"))
              .foregroundStyle(row.duplicate ? WorkbenchStyle.gold : WorkbenchStyle.teal)
          }.width(min: 90, ideal: 100)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .frame(height: 115)
        Text(L10n.text("Potential duplicates are initially deselected. Review their details before importing."))
          .font(.caption).foregroundStyle(.secondary)
        HStack {
          Spacer()
          Button(L10n.text("Import transactions", key: "import.applyTransactions")) {}
            .buttonStyle(.borderedProminent).disabled(true)
        }
      }.padding(WorkbenchStyle.panelInset)
    }
    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(WorkbenchStyle.teal.opacity(0.45)))
  }
}
