import AppContracts
import AppPresentation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

struct PhoneTransfer: View {
  @EnvironmentObject private var model: PhoneModel
  let exportedFilename: String?
  let choose: (PhoneImportKind) -> Void
  let restore: () -> Void
  let export: (PhoneExportKind) -> Void

  var body: some View {
    PhoneSection(L10n.text("Bring in data")) {
      PhoneCard {
        ForEach(PhoneImportKind.allCases) { kind in
          Button { choose(kind) } label: {
            PhoneRow(title: kind.title, detail: subtitle(kind), symbol: kind.symbol, next: true)
          }.buttonStyle(.plain).disabled(model.analyzing)
            .phoneTourTarget(kind == .pdf ? .imports : nil)
            .accessibilityIdentifier("phone.import.\(kind.rawValue)")
          if kind != PhoneImportKind.allCases.last { Divider().padding(.leading, 54) }
        }
      }
    }
    PhoneSection(L10n.text("Restore database backup")) {
      PhoneCard {
        Button(action: restore) {
          PhoneRow(title: L10n.text("Restore current portfolio"),
            detail: L10n.text("Review a backup before replacing the open portfolio."),
            symbol: "arrow.counterclockwise", next: true)
        }.buttonStyle(.plain).disabled(model.analyzing).accessibilityIdentifier("phone.import.restore-backup")
      }
    }
    PhoneSection(L10n.text("Save a copy")) {
      if let exportedFilename {
        PhoneCard {
          FinancialContent(minHeight: 48) {
            PhoneRow(title: L10n.text("Saved in Files"), detail: exportedFilename, symbol: "checkmark.circle")
              .accessibilityIdentifier("phone.export.saved")
          }
        }
      }
      PhoneCard {
        exportRow(L10n.text("Database backup"), detail: L10n.text("Open this copy in Cockpit on Mac or iPhone."), kind: .backup)
        Divider().padding(.leading, 54)
        exportRow(L10n.text("Export PP XML"), detail: L10n.text("Exchange portfolios with Portfolio Performance."), kind: .xml)
        Divider().padding(.leading, 54)
        exportRow(L10n.text("Export CSV"), detail: L10n.text("Save transactions as a CSV file."), kind: .csv)
      }
    }
  }

  private func exportRow(_ title: String, detail: String, kind: PhoneExportKind) -> some View {
    Button { export(kind) } label: {
      PhoneRow(title: title, detail: detail, symbol: "square.and.arrow.up", next: true)
    }.buttonStyle(.plain)
  }

  private func subtitle(_ kind: PhoneImportKind) -> String {
    switch kind {
    case .backup: L10n.text("Copy a local portfolio from a Cockpit backup.")
    case .xml: L10n.text("Open an unencrypted Portfolio Performance XML.")
    case .pdf: L10n.text("Review bank statements before adding transactions.")
    case .csv: L10n.text("Map CSV columns and preview transactions before importing.")
    case .tradeRepublic: L10n.text("Trade Republic transaction export with date, category, type, amount and currency.")
    case .xtb: L10n.text("XTB Cash Operations export. The filename starts with the account currency, for example EUR_Konto.csv.")
    case .positions: L10n.text("Review holdings as purchase transactions.")
    case .securities: L10n.text("Preview new securities and changes to existing securities.")
    case .quotes: L10n.text("Import historical quotes for one security.")
    case .flex: L10n.text("Export from a Flex Query with trades and cash transactions.")
    }
  }
}
