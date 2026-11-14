import DesignSystem
import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

package struct SecurityDiscoverySheet: View {
  @ObservedObject package var model: FeatureModel
  package let openExisting: (String) -> Void
  @Environment(\.dismiss) private var dismiss
  @FocusState private var queryFocused: Bool
  @State private var identity: UUID
  @State private var provider = SecurityDiscoveryProvider.defaultProvider
  @State private var query = ""
  @State private var answer: SecurityDiscoveryAnswer?
  @State private var selectedId: String?
  @State private var suggested: NativeEditorPresentation?
  @State private var error: String?
  @State private var task: Task<Void, Never>?
  @State private var generation = UUID()

  package init(model: FeatureModel, openExisting: @escaping (String) -> Void) {
    self.model = model
    self.openExisting = openExisting
    _identity = State(initialValue: model.documentIdentity)
  }

  package var body: some View {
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
        L10n.text("Search Securities"), L10n.text("Search catalogs from different data providers.")
      )
      HStack {
        Picker(L10n.text("Search Provider"), selection: $provider) {
          ForEach(SecurityDiscoveryProvider.allCases) { item in Text(item.title).tag(item) }
        }.frame(width: 248)
        TextField(L10n.text("Search Term"), text: $query, prompt: Text(provider.prompt))
          .focused($queryFocused).onSubmit(startSearch)
        Button(L10n.text("Search"), action: startSearch)
          .disabled(optional(query) == nil || task != nil || missingKey)
      }
      providerInfo
      if missingKey {
        EmptyPanel(
          L10n.text("API Key Required"),
          L10n.text("Add the key for %@ in Data Provider Settings.", provider.title),
          symbol: "key")
      } else if task != nil {
        HStack {
          ProgressView(L10n.text("Searching Securities")).controlSize(.small)
          Spacer()
          Button(L10n.text("Cancel Search"), action: resetResults)
        }.frame(minHeight: 56)
      } else if let error {
        Label(error, systemImage: "exclamationmark.circle")
          .foregroundStyle(.red).font(.subheadline)
      } else if rows.isEmpty {
        if let response {
          EmptyPanel(
            response.warnings.isEmpty
              ? L10n.text("No Results") : L10n.text("No Results in Partial Response"),
            L10n.text("Try a different search term or provider."), symbol: "magnifyingglass")
        } else {
          EmptyPanel(
            L10n.text("Find Security"), L10n.text("Enter a search term."), symbol: "magnifyingglass"
          )
        }
      } else {
        resultsTable(rows)
        if let selected {
          Text(
            L10n.text("Quote Source for New Security · %@", quoteProviderTitle(selected.provider))
          )
          .font(.caption).foregroundStyle(.secondary)
        }
      }
      if let response { responseNotes(response) }
      if !duplicates.isEmpty { duplicateList(duplicates) }
      Divider()
      HStack {
        Text(L10n.text("Results: %@", String(rows.count))).font(.caption).foregroundStyle(
          .secondary)
        Spacer()
        Button(L10n.text("Close"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(
          duplicates.isEmpty ? L10n.text("Use Selection …") : L10n.text("Create New Security …")
        ) {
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
      Label(L10n.text("More results are available. Refine your search."), systemImage: "ellipsis")
        .font(.caption).foregroundStyle(.secondary)
    }
  }

  @ViewBuilder private var providerInfo: some View {
    if provider.isinOnly {
      Text(L10n.text("%@ searches by ISIN only.", provider.title)).font(.caption)
        .foregroundStyle(.secondary)
    } else if provider == .coinGecko {
      Text(L10n.text("Search by name or coin ID. A CoinGecko demo key is optional."))
        .font(.caption).foregroundStyle(.secondary)
    }
    if missingKey {
      Button(L10n.text("Open Data Provider Settings …")) {
        cancelSearch()
        dismiss()
        model.selection = .settings
      }.buttonStyle(.link)
    }
  }

  private func resultsTable(_ rows: [SecuritySearchResult]) -> some View {
    SortableTable(rows, selection: $selectedId) { sort in
      TableColumn(L10n.text("Security"), sortUsing: sort.text("security", { $0.name })) {
        Text($0.name)
      }.width(min: 150, ideal: 235)
      TableColumn("Ticker", sortUsing: sort.text("ticker", { $0.symbol })) { Text($0.symbol) }
        .width(min: 63, ideal: 90)
      TableColumn(L10n.text("Exchange"), sortUsing: sort.text("exchange", { $0.exchange })) {
        Text($0.exchange ?? "—").lineLimit(1)
      }
      .width(min: 75, ideal: 105)
      TableColumn(L10n.text("Currency"), sortUsing: sort.text("currency", { $0.currency })) { row in
        Text(row.currency ?? L10n.text("Unknown", key: "report.unknown")).help(
          discoveryCurrency(row.currency) == nil
            ? L10n.text("Choose a currency when adding this security") : row.currency ?? "")
      }.width(min: 54, ideal: 70)
      TableColumn("ISIN", sortUsing: sort.text("isin", { $0.isin })) {
        Text($0.isin ?? "—").monospacedDigit()
      }.width(min: 88, ideal: 115)
    }.tableStyle(.inset(alternatesRowBackgrounds: true))
      .frame(height: tableHeight(rows.count, maxHeight: 250))
  }

  private func duplicateList(_ duplicates: [SecurityDuplicate]) -> some View {
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        Text(L10n.text("Possible Duplicates in Portfolio")).font(.subheadline.weight(.semibold))
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 6) {
            ForEach(duplicates) { duplicate in
              HStack {
                Text(duplicate.security.name).lineLimit(1)
                Text(duplicate.matchingFields).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(L10n.text("Open")) { open(duplicate.security.id) }
                  .accessibilityLabel(L10n.text("Open %@", duplicate.security.name))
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
      error = L10n.text("The security has been removed.")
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
