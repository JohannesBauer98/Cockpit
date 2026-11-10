import AppContracts
import AppPresentation
import MarketDataState
import PortfolioCore
import PortfolioMarketData
import SwiftUI

struct PhoneDiscoveredSecurity: Hashable {
  let security: Security

  static func == (lhs: Self, rhs: Self) -> Bool { lhs.security.id == rhs.security.id }
  func hash(into hasher: inout Hasher) { hasher.combine(security.id) }
}

struct PhoneSecurityDiscovery: View {
  @EnvironmentObject private var model: PhoneModel
  @State private var provider = SecurityDiscoveryProvider.portfolioPerformance
  @State private var query = ""
  @State private var generation = UUID()
  @State private var task: Task<Void, Never>?
  @State private var answer: SecurityDiscoveryAnswer?
  @State private var selected: String?
  @State private var error: String?
  let push: (PhoneRoute) -> Void

  private var request: SecurityDiscoveryRequest {
    SecurityDiscoveryRequest(project: model.stamp.identity, generation: generation, provider: provider, query: query)
  }

  var body: some View {
    let response = answer?.matching(request)
    let result = selected.flatMap { answer?.result(id: $0, matching: request) }
    let duplicates = result.map { securityDuplicates(isin: $0.isin, ticker: $0.symbol, in: model.document) } ?? []
    VStack(alignment: .leading, spacing: 15) {
      PhoneCard {
        Picker(L10n.text("Search Provider"), selection: $provider) {
          ForEach(SecurityDiscoveryProvider.allCases) { Text($0.title).tag($0) }
        }.padding(13)
        PhoneField(label: provider.prompt, value: $query)
          .accessibilityIdentifier("phone.discovery.query").onSubmit(search).padding(13)
      }
      if task != nil {
        ProgressView(L10n.text("Searching Securities"))
        Button(L10n.text("Cancel Search"), role: .cancel, action: reset)
      } else {
        PhoneAction(title: L10n.text("Search"), symbol: "magnifyingglass", action: search)
          .disabled(WorkbenchFormat.trimmed(query).isEmpty)
          .accessibilityIdentifier("phone.discovery.search")
      }
      if provider.requiresKey {
        Button(L10n.text("Provider API keys")) { push(.apiKeys) }
      }
      if let error {
        Label(error, systemImage: "exclamationmark.circle").font(.footnote)
      }
      if let response {
        if response.results.isEmpty {
          PhoneEmpty(title: L10n.text(response.warnings.isEmpty ? "No Results" : "No Results in Partial Response"),
            symbol: "magnifyingglass", detail: L10n.text("Try a different search term or provider."))
        } else {
          PhoneSection(L10n.text("Results: %@", String(response.results.count))) {
            PhoneCard {
              ForEach(response.results) { listing in
                Button { selected = listing.id } label: {
                  PhoneRow(title: listing.name,
                    detail: [listing.symbol, listing.exchange, listing.currency, listing.isin]
                      .compactMap { $0 }.joined(separator: " · "),
                    symbol: selected == listing.id ? "checkmark.circle.fill" : "circle")
                }.buttonStyle(.plain)
                  .accessibilityAddTraits(selected == listing.id ? .isSelected : [])
              }
            }
          }
        }
        ForEach(Array(response.warnings.enumerated()), id: \.offset) { warning in
          Label(warning.element, systemImage: "exclamationmark.triangle").font(.footnote)
        }
        if response.moreResultsAvailable {
          Text(L10n.text("More results are available. Refine your search.")).font(.footnote)
        }
      }
      if !duplicates.isEmpty {
        PhoneSection(L10n.text("Possible Duplicates in Portfolio")) {
          PhoneCard {
            ForEach(duplicates) { match in
              Button { push(.security(match.id)) } label: {
                PhoneRow(title: match.security.name, detail: match.matchingFields, next: true)
              }.buttonStyle(.plain)
            }
          }
        }
      }
      if let result {
        PhoneAction(title: L10n.text(duplicates.isEmpty ? "Use Selection …" : "Create New Security …"),
          symbol: "plus") {
          push(.discoveredSecurity(PhoneDiscoveredSecurity(security: discoveredSecurity(result))))
        }.accessibilityIdentifier("phone.discovery.use")
      }
    }
    .onChange(of: provider) { reset() }
    .onChange(of: query) { reset() }
    .onChange(of: model.stamp.identity) { reset() }
    .onDisappear { if task != nil { reset() } }
  }

  private func search() {
    guard model.isReady, !model.isPreview, task == nil, !WorkbenchFormat.trimmed(query).isEmpty else { return }
    reset()
    let current = request
    do {
      let text = try current.provider.searchQuery(current.query)
      let key = try current.provider.credential { try QuoteAPIKeyStore.read($0) }
      task = Task {
        defer { if current == request { task = nil } }
        do {
          let response = try await model.searchSecurities(text, current.provider.rawValue, key)
          guard !Task.isCancelled, current == request else { return }
          answer = SecurityDiscoveryAnswer(request: current, response: response)
          selected = response.results.first?.id
        } catch {
          guard !Task.isCancelled, current == request else { return }
          self.error = L10n.legacyText(error.localizedDescription)
        }
      }
    } catch { self.error = L10n.legacyText(error.localizedDescription) }
  }

  private func reset() {
    generation = UUID()
    task?.cancel()
    task = nil
    answer = nil
    selected = nil
    error = nil
  }
}
