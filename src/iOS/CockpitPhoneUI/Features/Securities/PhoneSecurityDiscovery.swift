import AppContracts
import AppPresentation
import MarketDataState
import PortfolioCore
import PortfolioMarketData
import SwiftUI

struct PhoneSecurityDiscovery: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var provider = SecurityDiscoveryProvider.defaultProvider
  @State private var query: String
  @State private var generation = UUID()
  @State private var task: Task<Void, Never>?
  @State private var answer: SecurityDiscoveryAnswer?
  @State private var error: String?
  @State private var suggestion: Security?
  @State private var showsEditor = false
  let stamp: DocumentStamp
  let openExisting: (String) -> Void

  init(query: String, stamp: DocumentStamp, openExisting: @escaping (String) -> Void) {
    _query = State(initialValue: query)
    self.stamp = stamp
    self.openExisting = openExisting
  }

  private var current: SecurityDiscoveryRequest {
    SecurityDiscoveryRequest(project: stamp.identity, generation: generation,
      provider: provider, query: query)
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          Picker(L10n.text("Provider"), selection: $provider) {
            ForEach(SecurityDiscoveryProvider.allCases) { Text($0.title).tag($0) }
          }.accessibilityIdentifier("phone.discovery.provider")
          PhoneSearchField(title: L10n.text("Search securities"), prompt: provider.prompt, text: $query)
            .accessibilityIdentifier("phone.discovery.query")
            .onSubmit(search)
          if task != nil {
            ProgressView()
            Button(L10n.text("Cancel Search"), action: reset)
          } else {
            Button(L10n.text("Search"), action: search)
              .accessibilityIdentifier("phone.discovery.search")
              .disabled(WorkbenchFormat.trimmed(query).isEmpty || hidden || stamp != model.stamp)
          }
        }
        if let error {
          Text(error).foregroundStyle(.secondary)
        }
        if let response = answer?.matching(current) {
          ForEach(response.warnings.indices, id: \.self) { Text(response.warnings[$0]).foregroundStyle(.secondary) }
          if response.moreResultsAvailable {
            Text(L10n.text("More results are available. Refine your search.")).foregroundStyle(.secondary)
          }
          if response.results.isEmpty {
            Text(L10n.text("No matching securities")).foregroundStyle(.secondary)
          }
          ForEach(response.results) { result in
            resultRow(result)
          }
        }
      }
      .navigationTitle(L10n.text("Search online"))
      #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(L10n.text("Cancel")) { dismiss() }
        }
      }
      .navigationDestination(isPresented: $showsEditor) {
        if let suggestion {
          ScrollView {
            VStack(alignment: .leading, spacing: 14) {
              if let error = model.error {
                PhoneMessages(title: L10n.text("Could not save changes"), messages: [error],
                  symbol: "exclamationmark.circle")
              }
              PhoneEntityEditor(kind: .security, id: nil, stamp: stamp, suggested: suggestion,
                close: { model.error = nil; showsEditor = false }, onDelete: {}, onSave: { dismiss() })
            }.padding(16)
          }
          .navigationTitle(L10n.text("Add security"))
          #if os(iOS)
          .navigationBarTitleDisplayMode(.inline)
          #endif
        }
      }
    }
    .onChange(of: provider) { reset() }
    .onChange(of: query) { reset() }
    .onChange(of: model.stamp) { if model.stamp.identity != stamp.identity { dismiss() } }
    .onDisappear { reset(); model.error = nil }
  }

  private func resultRow(_ result: SecuritySearchResult) -> some View {
    let duplicates = securityDuplicates(isin: result.isin, ticker: result.symbol, in: model.document)
    return VStack(alignment: .leading, spacing: 8) {
      Text(result.name).font(.headline)
      Text([result.symbol, result.exchange, result.isin, result.currency].compactMap { $0 }.joined(separator: " · "))
        .font(.caption).foregroundStyle(.secondary)
      if !duplicates.isEmpty {
        Text(L10n.text("Possible Duplicates in Portfolio")).font(.caption.weight(.semibold))
        ForEach(duplicates) { duplicate in
          Button {
            dismiss()
            openExisting(duplicate.id)
          } label: {
            Label("\(duplicate.security.name) · \(duplicate.matchingFields)", systemImage: "arrow.up.right")
          }.buttonStyle(.borderless)
        }
      }
      Button(L10n.text(duplicates.isEmpty ? "Use Selection …" : "Create New Security …")) {
        guard model.stamp == stamp, !hidden,
          let result = answer?.result(id: result.id, matching: current) else { return }
        model.error = nil
        suggestion = discoveredSecurity(result)
        showsEditor = true
      }.buttonStyle(.borderless)
        .disabled(hidden || model.stamp != stamp)
        .accessibilityIdentifier("phone.discovery.use")
    }.padding(.vertical, 4)
  }

  private func search() {
    guard task == nil, !hidden, stamp == model.stamp, !WorkbenchFormat.trimmed(query).isEmpty else { return }
    reset()
    let request = current
    do {
      let query = try provider.searchQuery(request.query)
      let key = try provider.credential { keyProvider in
        if keyProvider == .coinGecko, !QuoteAPIKeyStore.contains(keyProvider) { return nil }
        return try QuoteAPIKeyStore.read(keyProvider)
      }
      task = Task {
        defer { if current == request { task = nil } }
        do {
          let response = try await model.securitySearch(query, request.provider.rawValue, key)
          guard !Task.isCancelled, current == request, model.stamp == stamp else { return }
          answer = SecurityDiscoveryAnswer(request: request, response: response)
        } catch {
          guard !Task.isCancelled, current == request else { return }
          self.error = error.localizedDescription
        }
      }
    } catch { self.error = error.localizedDescription }
  }

  private func reset() {
    generation = UUID()
    task?.cancel()
    task = nil
    answer = nil
    error = nil
  }
}
