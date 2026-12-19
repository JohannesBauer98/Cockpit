import AppContracts
import AppPresentation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

struct PhoneDocuments: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.phoneTour) private var tour
  let push: (PhoneRoute) -> Void
  let openBackup: () -> Void
  let linkFile: () -> Void
  let locateBackup: (RecentPortfolio) -> Void

  var body: some View {
    if tour != .file {
      PhonePanelHeading(
        title: L10n.text("Your portfolios, on this iPhone"),
        subtitle: L10n.text("Create a portfolio or bring an exported Cockpit backup from your Mac.")
      ).padding(.bottom, 8)
    }
    if !model.session.recentPortfolios.isEmpty {
      PhoneSection(L10n.text("Recent portfolios")) {
        PhoneCard {
          ForEach(model.session.recentPortfolios) { entry in
            HStack(spacing: 0) {
              Button {
                if entry.isAvailable { model.openRecent(entry) } else { locateBackup(entry) }
              } label: {
                PhoneRow(title: entry.name,
                  detail: entry.linkedBookmark != nil ? L10n.text("Linked file")
                    : entry.isAvailable ? L10n.text("Stored on this iPhone") : L10n.text("File unavailable"),
                  symbol: "folder", next: true)
              }.buttonStyle(.plain).accessibilityIdentifier("phone.portfolio.recent")
              Menu {
                Button(L10n.text("Locate File …")) { locateBackup(entry) }
                Button(L10n.text("Remove from List")) { model.session.removeRecentPortfolio(entry) }
              } label: {
                Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                  .accessibilityLabel(L10n.text("More actions for %@", entry.name))
              }.accessibilityIdentifier("phone.portfolio.recent-actions")
            }
            Divider().padding(.leading, 54)
          }
        }
      }
    }
    VStack(alignment: .leading, spacing: PhoneControlMetrics.sectionSpacing) {
      PhoneAction(title: L10n.text("New portfolio"), symbol: "plus") { push(.create) }
      VStack(alignment: .leading, spacing: 6) {
        PhoneAction(title: L10n.text("Open linked portfolio"), symbol: "icloud", prominent: false, action: linkFile)
          .accessibilityIdentifier("phone.portfolio.link")
        Text(L10n.text("Changes are saved to the selected file in Files."))
          .font(.footnote).foregroundStyle(.secondary)
      }
      VStack(alignment: .leading, spacing: 6) {
        PhoneAction(title: L10n.text("Open a backup"), symbol: "externaldrive", prominent: false, action: openBackup)
        Text(L10n.text("Choose Browse in Files to find backups in iCloud Drive or On My iPhone."))
          .font(.footnote).foregroundStyle(.secondary)
      }
      if model.isReady {
        PhoneAction(title: L10n.text("Close Portfolio File"), symbol: "xmark.circle", prominent: false) {
          model.session.closeDatabase()
        }.accessibilityIdentifier("phone.portfolio.close")
      }
      if model.sampleURL != nil {
        PhoneAction(title: L10n.text("Open example portfolio"), symbol: "sparkles", prominent: false) {
          model.loadSample()
        }.accessibilityIdentifier("phone.portfolio.example")
      }
    }.phoneTourTarget(.file)
    if tour == nil {
      PhoneAction(title: L10n.text("Get started"), symbol: "questionmark.circle", prominent: false) {
        push(.onboarding)
      }
    }
  }
}

struct PhonePortfolioLoading: View {
  @Environment(\.colorScheme) private var scheme
  let title: String

  var body: some View {
    VStack(spacing: 14) {
      ProgressView().controlSize(.large).accessibilityHidden(true)
      Text(title).font(.headline).accessibilityAddTraits(.isHeader)
      Text(L10n.text("Cockpit is reading the file.")).font(.subheadline).foregroundStyle(.secondary)
    }
    .multilineTextAlignment(.center)
    .padding(24)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(PhoneTheme.canvas(scheme).ignoresSafeArea())
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("phone.portfolio.loading")
  }
}

struct PhoneCreate: View {
  @EnvironmentObject private var model: PhoneModel
  let close: () -> Void
  @State private var name = ""
  var body: some View {
    PhoneCard {
      PhoneField(label: L10n.text("Portfolio name"), value: $name).padding(14)
    }
    PhoneAction(title: L10n.text("Create portfolio"), symbol: "plus") {
      model.create(name)
    }.disabled(model.session.isOpeningDatabase || WorkbenchFormat.trimmed(name).isEmpty)
    PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: close)
  }
}
