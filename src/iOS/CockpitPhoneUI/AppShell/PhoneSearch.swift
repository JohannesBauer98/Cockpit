import AppContracts
import AppPresentation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

struct PhoneSearch: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  let push: (PhoneRoute) -> Void
  @State private var query = ""
  @State private var completed: Request?
  @State private var index: WorkbenchSearchIndex?

  private struct Request: Equatable {
    let stamp: DocumentStamp
    let hidden: Bool
  }

  var body: some View {
    let request = Request(stamp: model.stamp, hidden: hidden)
    PhoneField(label: L10n.text("Search in this portfolio"), value: $query)
    Group {
      if completed == request, let index {
        let matches = index.results(matching: query, visibility: visibility)
        if matches.isEmpty {
          PhoneEmpty(title: L10n.text("No Results"), symbol: "magnifyingglass")
        } else {
          PhoneSection(query.isEmpty ? L10n.text("Screens") : L10n.text("Results shown: %@", String(matches.count))) {
            PhoneCard {
              ForEach(matches) { result in
                Button { open(result.id) } label: {
                  PhoneRow(title: result.title, detail: result.subtitle, symbol: result.icon, next: true)
                }.buttonStyle(.plain)
              }
            }
          }
        }
      } else {
        ProgressView(L10n.text("Preparing Search")).frame(maxWidth: .infinity, minHeight: 80)
      }
    }.task(id: request) {
      let document = model.document
      let sections = AppSection.allCases.map { WorkbenchSearchSection($0, title: $0.phoneTitle) }
      let worker = Task.detached(priority: .userInitiated) {
        WorkbenchSearchIndex(document: document, sections: sections, hidesFinancialValues: request.hidden)
      }
      let result = await worker.value
      guard !Task.isCancelled else { return }
      index = result
      completed = request
    }
    .onChange(of: hidden) { if hidden { query = "" } }
  }

  private func open(_ destination: WorkbenchSearchDestination) {
    switch destination {
    case .section(let id):
      if let section = AppSection(rawValue: id) { push(section == .overview ? .home : .section(section)) }
    case .security(let id): push(.security(id))
    case .account(let id): push(.account(id))
    case .portfolio(let id): push(.portfolio(id))
    case .transaction(let id): push(.booking(id))
    }
  }
}
