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
  @State private var provider = SecurityDiscoveryProvider.portfolioPerformance
  @State private var query = ""
  @State private var answer: SecurityDiscoveryAnswer?
  @State private var selectedId: String?
  @State private var suggested: NativeEditorPresentation?
  @State private var error: String?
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
        NativeEditorSheet(presentation: suggested, model: model)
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
    let request = requestStamp
    let response = answer?.matching(request)
    let rows = response?.results ?? []
    let selected = rows.first { $0.id == selectedId }
    let duplicates =
      selected.map {
        securityDuplicates(isin: $0.isin, ticker: $0.symbol, in: model.document)
      } ?? []
    return VStack(alignment: .leading, spacing: 10) {
      PanelTitle(
        "Wertpapiere suchen", "Suche in den Katalogen verschiedener Datenanbieter."
      )
      HStack {
        Picker("Suchdienst", selection: $provider) {
          ForEach(SecurityDiscoveryProvider.allCases) { item in Text(item.title).tag(item) }
        }.frame(width: 248)
        TextField("Suchbegriff", text: $query, prompt: Text(provider.prompt))
          .focused($queryFocused).onSubmit(startSearch)
        Button("Suchen", action: startSearch)
          .disabled(optional(query) == nil || task != nil || missingKey)
      }
      providerInfo
      if missingKey {
        EmptyPanel(
          "API-Schlüssel erforderlich",
          "Hinterlege den Schlüssel für \(provider.title) in den Datenanbieter-Einstellungen.",
          symbol: "key")
      } else if task != nil {
        HStack {
          ProgressView("Wertpapiere werden gesucht").controlSize(.small)
          Spacer()
          Button("Suche abbrechen", action: resetResults)
        }.frame(minHeight: 56)
      } else if let error {
        Label(error, systemImage: "exclamationmark.circle")
          .foregroundStyle(.red).font(.subheadline)
      } else if rows.isEmpty {
        if let response {
          EmptyPanel(
            response.warnings.isEmpty ? "Keine Treffer" : "Keine Treffer in der Teilantwort",
            "Ändere den Suchbegriff oder den Suchdienst.", symbol: "magnifyingglass")
        } else {
          EmptyPanel("Wertpapier finden", "Gib einen Suchbegriff ein.", symbol: "magnifyingglass")
        }
      } else {
        resultsTable(rows)
        if let selected {
          Text("Kursquelle bei Übernahme · \(quoteProviderTitle(selected.provider))")
            .font(.caption).foregroundStyle(.secondary)
        }
      }
      if let response { responseNotes(response) }
      if !duplicates.isEmpty { duplicateList(duplicates) }
      Divider()
      HStack {
        Text("\(rows.count) Treffer").font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button("Schließen", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(duplicates.isEmpty ? "Übernehmen …" : "Als neues Wertpapier anlegen …") {
          if let selected { use(selected.id, from: request) }
        }
        .buttonStyle(.borderedProminent).disabled(selected == nil || task != nil)
      }
    }.padding(17).frame(width: 740)
      .onAppear { queryFocused = true }
  }

  @ViewBuilder private func responseNotes(_ response: SecuritySearchResponse) -> some View {
    ForEach(response.warnings.indices, id: \.self) { index in
      Label(response.warnings[index], systemImage: "exclamationmark.triangle")
        .font(.caption).foregroundStyle(.secondary)
    }
    if response.moreResultsAvailable {
      Label("Weitere Treffer verfügbar. Verfeinere den Suchbegriff.", systemImage: "ellipsis")
        .font(.caption).foregroundStyle(.secondary)
    }
  }

  @ViewBuilder private var providerInfo: some View {
    if provider.isinOnly {
      Text("\(provider.title) sucht ausschließlich nach ISIN.").font(.caption)
        .foregroundStyle(.secondary)
    } else if provider == .coinGecko {
      Text("Suche nach Name oder Coin-ID. Ein CoinGecko-Demo-Schlüssel ist optional.")
        .font(.caption).foregroundStyle(.secondary)
    }
    if missingKey {
      Button("Datenanbieter-Einstellungen öffnen …") {
        cancelSearch()
        dismiss()
        model.selection = .settings
      }.buttonStyle(.link)
    }
  }

  private func resultsTable(_ rows: [SecuritySearchResult]) -> some View {
    Table(rows, selection: $selectedId) {
      TableColumn("Wertpapier", value: \.name).width(min: 150, ideal: 235)
      TableColumn("Ticker", value: \.symbol).width(min: 63, ideal: 90)
      TableColumn("Börsenplatz") { Text($0.exchange ?? "—").lineLimit(1) }
        .width(min: 75, ideal: 105)
      TableColumn("Währung") { row in
        Text(row.currency ?? "Offen").help(
          discoveryCurrency(row.currency) == nil
            ? "Währung bei der Übernahme wählen" : row.currency ?? "")
      }.width(min: 54, ideal: 70)
      TableColumn("ISIN") { Text($0.isin ?? "—").monospacedDigit() }.width(min: 88, ideal: 115)
    }.tableStyle(.inset(alternatesRowBackgrounds: true))
      .frame(height: tableHeight(rows.count, maxHeight: 250))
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
  private var missingKey: Bool {
    provider.requiresKey && !model.configuredQuoteProviders.contains(provider.rawValue)
  }
  private var requestStamp: SecurityDiscoveryRequest {
    SecurityDiscoveryRequest(
      project: model.documentIdentity, generation: generation, provider: provider, query: query)
  }
  private func startSearch() {
    guard sameProject, optional(query) != nil, task == nil, !missingKey else { return }
    resetResults()
    do {
      let request = requestStamp
      let text = try request.provider.searchQuery(request.query)
      let key = try request.provider.credential { keyProvider in
        if keyProvider == .coinGecko
          && !model.configuredQuoteProviders.contains(keyProvider.rawValue)
        {
          return nil
        }
        return try QuoteAPIKeyStore.read(keyProvider)
      }
      task = Task {
        do {
          let response = try await searchSecuritiesResponse(
            query: text, provider: request.provider.rawValue, apiKey: key)
          guard !Task.isCancelled, sameProject, request == requestStamp else { return }
          answer = SecurityDiscoveryAnswer(request: request, response: response)
          selectedId = response.results.first?.id
        } catch {
          guard !Task.isCancelled, sameProject, request == requestStamp else { return }
          self.error = error.localizedDescription
        }
        task = nil
      }
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func use(_ id: String, from request: SecurityDiscoveryRequest) {
    guard sameProject, request == requestStamp,
      let result = answer?.result(id: id, matching: request)
    else { return }
    suggested = NativeEditorPresentation(
      .security(nil, suggested: discoveredSecurity(result)), model: model)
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
    answer = nil
    selectedId = nil
    error = nil
  }

  private func cancelSearch() {
    generation = UUID()
    task?.cancel()
    task = nil
  }
}
