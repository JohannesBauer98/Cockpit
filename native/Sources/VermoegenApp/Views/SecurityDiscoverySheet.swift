import Foundation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

struct SecurityDiscoverySheet: View {
  @ObservedObject var model: AppModel
  let openExisting: (String) -> Void
  @Environment(\.dismiss) private var dismiss
  @FocusState private var queryFocused: Bool
  @State private var identity: UUID
  @State private var provider = "PP"
  @State private var query = ""
  @State private var results: [SecuritySearchResult] = []
  @State private var selectedId: String?
  @State private var suggested: Security?
  @State private var error: String?
  @State private var attempted = false
  @State private var task: Task<Void, Never>?
  @State private var generation = UUID()

  init(model: AppModel, openExisting: @escaping (String) -> Void) {
    self.model = model
    self.openExisting = openExisting
    _identity = State(initialValue: model.documentIdentity)
  }

  var body: some View {
    Group {
      if let suggested {
        NativeEditorSheet(editor: .security(nil, suggested: suggested), model: model)
      } else {
        searchContent
      }
    }
    .onChange(of: query) { _, _ in resetResults() }
    .onChange(of: provider) { _, _ in resetResults() }
    .onChange(of: model.documentIdentity) { _, _ in closeWhenUnavailable() }
    .onChange(of: model.databaseReady) { _, _ in closeWhenUnavailable() }
    .onDisappear { cancelSearch() }
  }

  private var searchContent: some View {
    let selected = results.first { $0.id == selectedId }
    let duplicates =
      selected.map {
        securityDuplicates(isin: $0.isin, ticker: $0.symbol, in: model.document)
      } ?? []
    return VStack(alignment: .leading, spacing: 10) {
      PanelTitle(
        "Wertpapiere suchen", "Suche nach Name, ISIN oder Ticker bei einem öffentlichen Kursdienst."
      )
      HStack {
        Picker("Suchdienst", selection: $provider) {
          Text("Portfolio Performance").tag("PP")
          Text("Yahoo Finance").tag("YAHOO")
        }.frame(width: 225)
        TextField("Suchbegriff", text: $query, prompt: Text("Name, ISIN oder Ticker"))
          .focused($queryFocused).onSubmit(startSearch)
        Button("Suchen", action: startSearch).disabled(optional(query) == nil || task != nil)
      }
      if task != nil {
        HStack {
          ProgressView("Wertpapiere werden gesucht").controlSize(.small)
          Spacer()
          Button("Suche abbrechen", action: resetResults)
        }.frame(minHeight: 56)
      } else if let error {
        Label(error, systemImage: "exclamationmark.circle")
          .foregroundStyle(.red).font(.subheadline)
      } else if results.isEmpty {
        EmptyPanel(
          attempted ? "Keine Treffer" : "Wertpapier finden",
          attempted ? "Ändere den Suchbegriff oder den Suchdienst." : "Gib einen Suchbegriff ein.",
          symbol: "magnifyingglass")
      } else {
        resultsTable
      }
      if !duplicates.isEmpty { duplicateList(duplicates) }
      Divider()
      HStack {
        Text("\(results.count) Treffer").font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button("Schließen", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(duplicates.isEmpty ? "Übernehmen …" : "Als neues Wertpapier anlegen …") {
          if let selected { use(selected) }
        }
        .buttonStyle(.borderedProminent).disabled(selected == nil || task != nil)
      }
    }.padding(17).frame(width: 740)
      .onAppear { queryFocused = true }
  }

  private var resultsTable: some View {
    Table(results, selection: $selectedId) {
      TableColumn("Wertpapier", value: \.name).width(min: 150, ideal: 235)
      TableColumn("Ticker", value: \.symbol).width(min: 63, ideal: 90)
      TableColumn("Börsenplatz") { Text($0.exchange ?? "—").lineLimit(1) }
        .width(min: 75, ideal: 105)
      TableColumn("Währung") { Text($0.currency ?? "—") }.width(min: 54, ideal: 70)
      TableColumn("ISIN") { Text($0.isin ?? "—").monospacedDigit() }.width(min: 88, ideal: 115)
    }.tableStyle(.inset(alternatesRowBackgrounds: true))
      .frame(height: tableHeight(results.count, maxHeight: 250))
  }

  private func duplicateList(_ duplicates: [SecurityDuplicate]) -> some View {
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        Text("Mögliche Dubletten im Portfolio").font(.subheadline.weight(.semibold))
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 6) {
            ForEach(duplicates) { duplicate in
              HStack {
                Text(duplicate.security.name).lineLimit(1)
                Text(duplicate.matchingFields).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Öffnen") { open(duplicate.security.id) }
                  .accessibilityLabel("\(duplicate.security.name) öffnen")
              }
            }
          }
        }.frame(height: min(CGFloat(duplicates.count) * 27, 115))
      }.padding(10)
    }
  }

  private var sameProject: Bool { model.databaseReady && model.documentIdentity == identity }

  private func startSearch() {
    guard sameProject, let text = optional(query), task == nil else { return }
    resetResults()
    attempted = true
    let provider = provider
    let request = generation
    task = Task {
      do {
        let matches = try await searchSecurities(query: text, provider: provider)
        guard !Task.isCancelled, sameProject, request == generation else { return }
        results = matches
        selectedId = matches.first?.id
      } catch {
        guard !Task.isCancelled, sameProject, request == generation else { return }
        self.error = error.localizedDescription
      }
      task = nil
    }
  }

  private func use(_ result: SecuritySearchResult) {
    guard sameProject else { return }
    suggested = Security(
      id: UUID().uuidString, name: result.name, currency: discoveryCurrency(result.currency) ?? "",
      isin: result.isin, wkn: result.wkn, ticker: result.symbol, feed: result.provider,
      feedUrl: result.feedURL, feedProperties: result.feedProperties)
  }

  private func open(_ id: String) {
    guard sameProject else { return }
    guard model.document.securities.contains(where: { $0.id == id }) else {
      error = "Das Wertpapier wurde inzwischen entfernt."
      return
    }
    openExisting(id)
    dismiss()
  }

  private func closeWhenUnavailable() {
    if !sameProject {
      cancelSearch()
      dismiss()
    }
  }

  private func resetResults() {
    cancelSearch()
    results = []
    selectedId = nil
    error = nil
    attempted = false
  }

  private func cancelSearch() {
    generation = UUID()
    task?.cancel()
    task = nil
  }
}
