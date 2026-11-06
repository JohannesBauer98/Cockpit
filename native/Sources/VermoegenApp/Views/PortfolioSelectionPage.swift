import SwiftUI

struct PortfolioSelectionPage: View {
  @ObservedObject var model: AppModel
  @Environment(\.scenePhase) private var scenePhase
  @State private var unavailableURLs: Set<URL> = []

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
        PageTitle(
          title: L10n.text("Vermögen auswählen"),
          subtitle: L10n.text("Jedes Vermögen wird in einer eigenen SQLite-Datei gespeichert.")
        ) {
          HStack(spacing: 8) {
            Button(action: model.chooseNewDatabase) {
              Label(L10n.text("Neues Vermögen …"), systemImage: "doc.badge.plus")
            }
            Button(action: model.chooseOpenDatabase) {
              Label(L10n.text("Datei öffnen …"), systemImage: "folder")
            }
            .buttonStyle(.borderedProminent)
          }
        }
        if model.recentPortfolios.isEmpty {
          Panel {
            EmptyPanel(
              L10n.text("Noch kein Vermögen in der Liste"),
              L10n.text("Öffne eine vorhandene Datei oder lege ein neues Vermögen an."),
              symbol: "externaldrive")
          }
        } else {
          Panel {
            VStack(alignment: .leading, spacing: 0) {
              PanelTitle(L10n.text("Bekannte Vermögen")).padding(WorkbenchStyle.panelInset)
              ForEach(model.recentPortfolios) { entry in
                Divider().padding(.horizontal, WorkbenchStyle.panelInset)
                portfolioRow(entry)
              }
            }
          }
        }
        Panel {
          VStack(alignment: .leading, spacing: 11) {
            PanelTitle(L10n.text("Einstellungen"))
            LanguageSettingRow()
          }.padding(WorkbenchStyle.panelInset)
        }
      }
      .frame(maxWidth: 860)
      .padding(.horizontal, 26)
      .padding(.vertical, 42)
      .frame(maxWidth: .infinity)
    }
    .background(WorkbenchStyle.background)
    .navigationTitle("Vermögen")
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
          in: RoundedRectangle(cornerRadius: 8))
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
          Text(L10n.text("Datei nicht erreichbar")).font(.caption).foregroundStyle(.secondary)
        }
      }
      Spacer(minLength: 6)
      if available {
        Button(L10n.text("Öffnen")) {
          model.openDatabase(entry.url)
          refreshAvailability()
        }
          .accessibilityLabel(L10n.text("Vermögen %@ öffnen", entry.name))
      } else {
        Button(L10n.text("Datei neu auswählen …")) { model.chooseOpenDatabase(replacing: entry) }
          .accessibilityLabel(L10n.text("Datei für %@ neu auswählen", entry.name))
      }
      Menu {
        if available {
          Button(L10n.text("Datei neu auswählen …")) { model.chooseOpenDatabase(replacing: entry) }
        }
        Button(L10n.text("Aus Liste entfernen")) { model.removeRecentPortfolio(entry) }
      } label: {
        Label(L10n.text("Weitere Aktionen für %@", entry.name), systemImage: "ellipsis.circle")
          .labelStyle(.iconOnly)
      }
      .menuStyle(.borderlessButton)
      .menuIndicator(.hidden)
      .fixedSize()
      .help(L10n.text("Weitere Aktionen für %@", entry.name))
    }
    .padding(.horizontal, WorkbenchStyle.panelInset)
    .padding(.vertical, 12)
  }

  private func refreshAvailability() {
    unavailableURLs = Set(model.recentPortfolios.filter { !$0.isAvailable }.map(\.url))
  }
}
