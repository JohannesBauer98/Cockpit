import PortfolioCore
import SwiftUI

struct WorkbenchSearchSheet: View {
  let document: PortfolioDocument
  let stamp: DocumentStamp
  let sections: [WorkbenchSearchSection]
  let open: (WorkbenchSearchDestination) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @FocusState private var searchFocused: Bool
  @State private var query = ""
  @State private var index: WorkbenchSearchIndex?
  @State private var matches: [WorkbenchSearchResult] = []
  @State private var selected: WorkbenchSearchDestination?

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 10) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          .accessibilityHidden(true)
        TextField(
          L10n.text("Im Vermögen suchen"), text: $query,
          prompt: Text(L10n.text("Ansicht, Name, ISIN oder Buchung"))
        )
        .textFieldStyle(.plain).font(.title3).focused($searchFocused)
        .onKeyPress(.upArrow) { move(-1) }
        .onKeyPress(.downArrow) { move(1) }
        .onSubmit(openSelection)
      }.padding(16)
      Divider()
      if index == nil {
        ProgressView(L10n.text("Suche wird vorbereitet")).frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if matches.isEmpty {
        EmptyPanel(
          L10n.text("Keine Treffer"),
          hidesFinancialValues
            ? L10n.text("Suche nach einem Namen, einem Kürzel oder einer Buchungsart.")
            : L10n.text("Suche nach einem Namen, einem Kürzel oder einem Buchungstext."),
          symbol: "magnifyingglass"
        )
        .frame(maxHeight: .infinity)
      } else {
        ScrollViewReader { reader in
          List(matches) { result in
            Button {
              open(result.id)
            } label: {
              resultLabel(result)
            }
            .buttonStyle(.plain)
            .listRowBackground(
              result.id == selected ? WorkbenchStyle.teal.opacity(0.13) : Color.clear
            )
            .accessibilityAddTraits(result.id == selected ? .isSelected : [])
            .id(result.id)
          }.listStyle(.plain)
            .onChange(of: selected) { _, id in
              if let id { reader.scrollTo(id, anchor: .center) }
            }
        }
      }
      Divider()
      HStack {
        Text(query.isEmpty ? L10n.text("Ansichten") : L10n.text("%@ angezeigte Treffer", String(matches.count)))
          .font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button(L10n.text("Schließen"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(L10n.text("Öffnen"), action: openSelection).buttonStyle(.borderedProminent)
          .keyboardShortcut(.defaultAction).disabled(selected == nil)
      }.padding(13)
    }
    .frame(width: 625, height: 450)
    .onAppear { searchFocused = true }
    .onChange(of: query) { _, _ in updateMatches() }
    .onChange(of: visibility) { _, _ in updateMatches() }
    .task(id: stamp) {
      let document = document
      let sections = sections
      let hidesFinancialValues = hidesFinancialValues
      let result = await Task.detached(priority: .userInitiated) {
        WorkbenchSearchIndex(
          document: document, sections: sections, hidesFinancialValues: hidesFinancialValues)
      }.value
      guard !Task.isCancelled else { return }
      index = result
      updateMatches()
    }
  }

  private func resultLabel(_ result: WorkbenchSearchResult) -> some View {
    HStack(spacing: 11) {
      Image(systemName: result.icon)
        .foregroundStyle(WorkbenchStyle.teal)
        .frame(width: 24)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(result.title).font(.subheadline.weight(.medium)).lineLimit(1)
        Text(result.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
      }
      Spacer(minLength: 0)
    }.padding(.vertical, 5).contentShape(Rectangle())
      .accessibilityElement(children: .combine)
  }

  private func updateMatches() {
    matches = index?.results(matching: query, visibility: visibility) ?? []
    selected = matches.first?.id
  }

  private func move(_ direction: Int) -> KeyPress.Result {
    guard !matches.isEmpty else { return .ignored }
    let current = matches.firstIndex { $0.id == selected } ?? 0
    selected = matches[min(max(0, current + direction), matches.count - 1)].id
    return .handled
  }

  private func openSelection() {
    if let selected { open(selected) }
  }
}
