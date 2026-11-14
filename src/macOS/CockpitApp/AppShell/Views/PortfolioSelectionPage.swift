import AppContracts
import AppInterface
import DesktopComponents
import FeatureAccounts
import FeatureAllocation
import FeatureAnalysis
import FeatureBookings
import FeatureCurrencies
import FeatureDashboards
import FeatureImports
import FeaturePayments
import FeaturePlanning
import FeatureSecurities
import FeatureSettings
import SwiftUI

struct PortfolioSelectionPage: View {
  @ObservedObject var model: FeatureModel
  @Environment(\.scenePhase) private var scenePhase
  @State private var unavailableURLs: Set<URL> = []

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
        PageTitle(
          title: L10n.text("Choose a Portfolio File"),
          subtitle: L10n.text("Each portfolio is stored in its own SQLite file.")
        ) {
          HStack(spacing: 8) {
            Button(action: model.chooseNewDatabase) {
              Label(L10n.text("New Portfolio File …"), systemImage: "doc.badge.plus")
            }
            Button(action: model.chooseOpenDatabase) {
              Label(L10n.text("Open File …"), systemImage: "folder")
            }
            .buttonStyle(.borderedProminent)
          }.guidanceTarget("files")
        }
        if model.recentPortfolios.isEmpty {
          Panel {
            EmptyPanel(
              L10n.text("No Portfolio Files Listed"),
              L10n.text("Open an existing file or create a new portfolio."),
              symbol: "externaldrive")
          }
        } else {
          Panel {
            VStack(alignment: .leading, spacing: 0) {
              PanelTitle(L10n.text("Known Portfolio Files")).padding(WorkbenchStyle.panelInset)
              ForEach(model.recentPortfolios) { entry in
                Divider().padding(.horizontal, WorkbenchStyle.panelInset)
                portfolioRow(entry)
              }
            }
          }
        }
        Panel {
          VStack(alignment: .leading, spacing: 11) {
            PanelTitle(L10n.text("Settings"))
            LanguageSettingRow()
          }.padding(WorkbenchStyle.panelInset)
        }
      }
      .frame(maxWidth: 1080)
      .padding(.horizontal, 26)
      .padding(.vertical, 42)
      .frame(maxWidth: .infinity)
    }
    .background(WorkbenchStyle.background)
    .navigationTitle("Cockpit")
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { refreshAvailability() }
    }
    .onChange(of: model.recentPortfolios.map(\.url), initial: true) { _, _ in
      refreshAvailability()
    }
  }

  private func portfolioRow(_ entry: RecentPortfolio) -> some View {
    let available = !unavailableURLs.contains(entry.url)
    let path = entry.url.path
    return HStack(spacing: 12) {
      Image(systemName: available ? "externaldrive" : "externaldrive.badge.exclamationmark")
        .font(.system(size: 16, weight: .medium))
        .foregroundStyle(available ? WorkbenchStyle.teal : Color.secondary)
        .frame(width: 34, height: 34)
        .background(
          (available ? WorkbenchStyle.teal : Color.secondary).opacity(0.12),
          in: RoundedRectangle(cornerRadius: 8)
        )
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text(entry.name).font(.headline).lineLimit(1).help(entry.name)
        Text(path)
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .truncationMode(.middle)
          .help(path)
          .textSelection(.enabled)
        if !available {
          Text(L10n.text("File Unavailable")).font(.caption).foregroundStyle(.secondary)
        }
      }
      Spacer(minLength: 6)
      if available {
        Button(L10n.text("Open")) {
          Task {
            await model.openDatabase(entry.url)
            refreshAvailability()
          }
        }
        .accessibilityLabel(L10n.text("Open portfolio %@", entry.name))
      } else {
        Button(L10n.text("Locate File …")) { model.chooseOpenDatabase(replacing: entry) }
          .accessibilityLabel(L10n.text("Locate file for %@", entry.name))
      }
      Menu {
        if available {
          Button(L10n.text("Locate File …")) { model.chooseOpenDatabase(replacing: entry) }
        }
        Button(L10n.text("Remove from List")) { model.removeRecentPortfolio(entry) }
          .help(L10n.text("Removing this entry keeps the portfolio file on disk."))
      } label: {
        Label(L10n.text("More actions for %@", entry.name), systemImage: "ellipsis.circle")
          .labelStyle(.iconOnly)
      }
      .menuStyle(.borderlessButton)
      .menuIndicator(.hidden)
      .fixedSize()
      .help(L10n.text("More actions for %@", entry.name))
    }
    .padding(.horizontal, WorkbenchStyle.panelInset)
    .padding(.vertical, 12)
  }

  private func refreshAvailability() {
    unavailableURLs = Set(model.recentPortfolios.filter { !$0.isAvailable }.map(\.url))
  }
}
