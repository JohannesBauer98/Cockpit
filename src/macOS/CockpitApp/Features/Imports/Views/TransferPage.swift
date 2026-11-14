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

package struct TransferPage: View {
  @ObservedObject package var model: FeatureModel
  @State private var restore = false
  @State private var task = ImportTask.statements

  private enum ImportTask: String, CaseIterable, Identifiable {
    case statements = "Statements & transactions"
    case portfolio = "Portfolio Performance XML"
    case positions = "Positions CSV"
    case securities = "Securities CSV"
    var id: Self { self }
    var title: String {
      switch self {
      case .statements: L10n.text("Statements & transactions")
      case .portfolio: L10n.text("Portfolio Performance XML")
      case .positions: L10n.text("Positions CSV")
      case .securities: L10n.text("Securities CSV")
      }
    }
    var symbol: String {
      switch self {
      case .statements: "doc.text.magnifyingglass"
      case .portfolio: "briefcase"
      case .positions: "chart.bar.doc.horizontal"
      case .securities: "list.bullet.rectangle"
      }
    }
  }
  @State private var restoreStamp: DocumentStamp?

  package var body: some View {
    PageTitle(
      L10n.text("Import & Export"),
      L10n.text("Exchange portfolios, transactions and security data locally."))
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], spacing: 12) {
      ForEach(ImportTask.allCases) { item in
        Button { task = item } label: {
          VStack(alignment: .leading, spacing: 10) {
            Image(systemName: item.symbol).font(.title2)
              .foregroundStyle(WorkbenchStyle.accent)
            Text(item.title).font(.headline)
          }.frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            .padding(14)
            .background(task == item ? WorkbenchStyle.accent.opacity(0.12) : WorkbenchStyle.panel,
              in: RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner))
            .overlay(RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner)
              .strokeBorder(task == item ? WorkbenchStyle.accent : .clear, lineWidth: 2))
        }.buttonStyle(.plain).accessibilityAddTraits(task == item ? .isSelected : [])
      }
    }
    switch task {
    case .portfolio:
      Panel {
        VStack(alignment: .leading, spacing: 12) {
          ActionLine(
            symbol: "doc.badge.plus", title: L10n.text("Import portfolio"),
            detail: L10n.text(
              "Import securities, accounts, portfolios, transactions and settings from a PP XML file."
            )
          ) {
            Button(L10n.text("Choose XML file …"), action: model.chooseImport)
              .buttonStyle(.borderedProminent)
          }
          DataWarnings(title: L10n.text("Import notes"), messages: model.document.warnings)
        }.padding(WorkbenchStyle.panelInset)
      }
    case .statements:
      BookingImportPanel(model: model, kind: .pdf)
    case .positions:
      FinancialContent {
        Panel { PositionCSVImportPanel(model: model).padding(WorkbenchStyle.panelInset) }
      }
    case .securities:
      FinancialContent {
        Panel { SecurityCSVImportPanel(model: model).padding(WorkbenchStyle.panelInset) }
          .id(model.documentIdentity)
      }
    }
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle(
          L10n.text("Export data"),
          L10n.text("For Portfolio Performance, spreadsheets or a local backup"))
        ActionLine(
          symbol: "doc.text", title: L10n.text("Portfolio Performance XML"),
          detail: L10n.text("Save the portfolio in the exchange format.")
        ) {
          Button(L10n.text("Export XML …"), action: model.chooseExport)
        }
        Divider()
        ActionLine(
          symbol: "tablecells", title: L10n.text("Transaction journal as CSV"),
          detail: L10n.text("Save transactions for analysis in spreadsheet apps.")
        ) {
          Button(L10n.text("Export CSV …"), action: exportBookings)
        }
      }.padding(WorkbenchStyle.panelInset)
    }
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle(L10n.text("Backup & recovery"))
        ActionLine(
          symbol: "externaldrive", title: L10n.text("Database backup"),
          detail: L10n.text("Create a SQLite backup of the local portfolio.")
        ) {
          Button(L10n.text("Save backup …"), action: model.chooseBackup)
          Button(L10n.text("Restore …")) {
            restoreStamp = DocumentStamp(model)
            restore = true
          }
        }
      }.padding(WorkbenchStyle.panelInset)
    }
    Color.clear.frame(height: 0).confirmationDialog(
      L10n.text("Restore database backup?"), isPresented: $restore, titleVisibility: .visible
    ) {
      Button(L10n.text("Choose backup"), role: .destructive) {
        if let restoreStamp { model.chooseRestore(expected: restoreStamp) }
      }
      Button(L10n.text("Cancel"), role: .cancel) {}
    } message: {
      Text(
        L10n.text(
          "The backup replaces the open portfolio data. You can recover the previous version from the change history."
        )
      )
    }
  }

  private func exportBookings() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.commaSeparatedText]
    panel.nameFieldStringValue = "Buchungen.csv"
    if panel.runModal() == .OK, let url = panel.url {
      do {
        try exportCSV(model.document).write(to: url, atomically: true, encoding: .utf8)
        model.status = L10n.text("Transaction journal exported")
      } catch { model.error = error.localizedDescription }
    }
  }

  package init(model: FeatureModel) {
    self.model = model
  }
}

package struct ContextualBookingImportPage: View {
  @ObservedObject package var model: FeatureModel
  package let launch: BookingImportLaunch
  package let back: () -> Void
  package let openGeneralImport: () -> Void

  package var body: some View {
    Button(action: back) {
      Label(L10n.text("Back to account or portfolio"), systemImage: "chevron.left")
    }.buttonStyle(.borderless)
    PageTitle(
      title: L10n.text("Import transactions"),
      subtitle: L10n.text(
        "Review the preselected destinations and confirm the transactions in the preview.")
    ) {
      Button(L10n.text("All import options"), action: openGeneralImport)
    }
    if model.databaseReady,
      let targets = launch.initialTargets(in: model.document, project: model.documentIdentity)
    {
      let kind: ImportKind =
        switch launch.format {
        case .csv: .csv
        case .pdf: .pdf
        }
      BookingImportPanel(
        model: model, kind: kind, initialTargets: targets, project: launch.project
      ).id(launch.id)
    } else {
      DataWarnings(
        title: L10n.text("Import destination unavailable"),
        messages: [L10n.text("Open an existing cash or portfolio and start the import again.")])
    }
  }

  package init(
    model: FeatureModel, launch: BookingImportLaunch, back: @escaping () -> Void,
    openGeneralImport: @escaping () -> Void
  ) {
    self.model = model
    self.launch = launch
    self.back = back
    self.openGeneralImport = openGeneralImport
  }
}
