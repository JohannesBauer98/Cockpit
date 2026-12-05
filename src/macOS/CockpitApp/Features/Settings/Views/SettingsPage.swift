import AppContracts
import AppInterface
import AppKit
import DesignSystem
import Foundation
import PortfolioMarketData
import SwiftUI

package struct SettingsPage: View {
  @ObservedObject package var model: FeatureModel
  @Binding package var showsInactiveAssets: Bool
  let customizeSidebar: () -> Void
  private let previewingSave: Bool
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var draft: SettingsDraft
  @State private var undo = false
  @State private var category: Category

  private enum Category: CaseIterable, Hashable, Identifiable {
    case general, portfolio, providers, history
    var id: Self { self }
    var title: String {
      switch self {
      case .general: L10n.text("General")
      case .portfolio: L10n.text("Portfolio")
      case .providers: L10n.text("Data Providers")
      case .history: L10n.text("Change History")
      }
    }
  }
  @State private var quoteKeys: [QuoteAPIProvider: String] = [:]

  package init(
    model: FeatureModel, showsInactiveAssets: Binding<Bool>, previewingSave: Bool = false,
    customizeSidebar: @escaping () -> Void
  ) {
    self.customizeSidebar = customizeSidebar
    self.previewingSave = previewingSave
    self.model = model
    _showsInactiveAssets = showsInactiveAssets
    _draft = State(initialValue: SettingsDraft(document: model.document))
    _category = State(initialValue: previewingSave ? .portfolio : .general)
  }

  package var body: some View {
    PageTitle(
      L10n.text("Settings"),
      L10n.text("Interface language, base currency, exchange rates and change history."))
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      Picker(L10n.text("Settings"), selection: $category) {
        ForEach(Category.allCases) { item in
          Text(item.title).tag(item)
        }
      }.workbenchPagePicker()
      switch category {
      case .general: generalSettings
      case .portfolio: portfolioSettings; exchangeSettings
      case .providers: ppSettings; providerSettings
      case .history: historySettings
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityIdentifier("settings-workbench")
    Color.clear.frame(height: 0)
      .onChange(of: model.document.baseCurrency) { _, value in draft.currency = value }
      .trackPortfolioDraft(
        draft.currency.uppercased() != model.document.baseCurrency
          || quoteKeys.values.contains { !WorkbenchFormat.trimmed($0).isEmpty },
        in: model
      )
      .confirmationDialog(
        L10n.text("Undo the last change?"), isPresented: $undo,
        titleVisibility: .visible
      ) {
        Button(L10n.text("Undo"), role: .destructive) { Task { await model.moveHistoryInBackground(redo: false) } }
          .disabled(model.isSavingPortfolio)
        Button(L10n.text("Cancel"), role: .cancel) {}
      } message: {
        Text(
          (hidesFinancialValues ? nil : model.history.first.map { L10n.legacyText($0.description) })
            ?? L10n.text("This restores the portfolio to its previous state."))
      }
  }

  private var generalSettings: some View {
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle(L10n.text("General"))
        LanguageSettingRow()
        Divider()
        ActionLine(
          symbol: "hand.raised", title: L10n.text("Privacy Policy"),
          detail: L10n.text("How Cockpit handles your data.")
        ) {
          Link(destination: PrivacyPolicy.url) {
            Label(L10n.text("Open in Browser"), systemImage: "arrow.up.right")
          }
          .accessibilityLabel(L10n.text("Open Privacy Policy in Browser"))
        }
        Divider()
        ActionLine(
          symbol: "rectangle.leftthird.inset.filled", title: L10n.text("Sidebar"),
          detail: L10n.text("Arrange groups and choose which destinations appear.")
        ) {
          Button(L10n.text("Customize Sidebar"), action: customizeSidebar)
        }
        Divider()
        ActionLine(
          symbol: "eye", title: L10n.text("Show Inactive Items"),
          detail: L10n.text(
            "Includes inactive securities, accounts and portfolios in filtered views.")
        ) {
          Toggle(L10n.text("Show Inactive Items"), isOn: $showsInactiveAssets)
            .toggleStyle(.switch)
            .labelsHidden()
        }
        Divider()
        ActionLine(
          symbol: "equal.circle", title: L10n.text("Cost Basis Method"),
          detail: L10n.text(
            "Method for calculating cost basis and capital gains on open positions.")
        ) {
          Picker(L10n.text("Cost Basis Method"), selection: $model.costMethod) {
            Text("FIFO").tag("fifo")
            Text(L10n.text("Moving Average")).tag("movingAverage")
          }.labelsHidden().frame(maxWidth: 210)
        }

      }.padding(14)
    }
  }

  private var portfolioSettings: some View {
    let saving = previewingSave || model.isSavingPortfolio
    return Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle("Portfolio", L10n.text("Base currency and local data"))
        ActionLine(
          symbol: "eurosign.circle", title: L10n.text("Base Currency"),
          detail: L10n.text("Currency used to value all your holdings.")
        ) {
          TextField(L10n.text("Base Currency"), text: $draft.currency).labelsHidden().frame(
            width: 62)
            .disabled(saving)
          Button(L10n.text("Save"), action: saveCurrency).disabled(
            saving || draft.currency.uppercased() == model.document.baseCurrency)
        }
        if let url = model.activeDatabaseURL {
          Divider()
          ActionLine(symbol: "externaldrive", title: model.projectName, detail: url.path) {
            Button(L10n.text("Show in Finder")) {
              NSWorkspace.shared.activateFileViewerSelecting([url])
            }
          }
        }
      }.padding(14)
    }
  }

  private var exchangeSettings: some View {
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle(
          L10n.text("Exchange Rates"),
          L10n.text("Historical reference rates for currency conversion"))
        ActionLine(
          symbol: "globe.europe.africa", title: L10n.text("European Central Bank"),
          detail: rateDetail
        ) {
          if model.exchangeRatesUpdating {
            ProgressView().controlSize(.small).accessibilityLabel(
              L10n.text("Loading ECB rates"))
          }
          Button(action: model.updateExchangeRates) {
            Label(L10n.text("Update Exchange Rates"), systemImage: "arrow.clockwise")
          }.disabled(model.exchangeRatesUpdating)
        }
      }.padding(14)
    }
  }

  private var ppSettings: some View {
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle("Portfolio Performance", L10n.text("Quote service access"))
        ActionLine(
          symbol: "person.crop.circle",
          title: model.ppSignedIn ? L10n.text("Signed in with PP ID") : "PP-ID",
          detail:
            L10n.text(
              "Signing in opens your browser. Cockpit stores the credentials in its own macOS Keychain entry."
            )
        ) {
          if model.ppSigningIn {
            ProgressView().controlSize(.small).accessibilityLabel(
              L10n.text("Signing in through the browser"))
            Button(L10n.text("Cancel Sign-In"), action: model.cancelPPSignIn)
          } else if model.ppSignedIn {
            Button(L10n.text("Sign Out"), action: model.signOutOfPP)
          } else {
            Button(L10n.text("Sign In with PP ID …"), action: model.signInToPP)
          }
        }
      }.padding(14)
    }
  }

  private var providerSettings: some View {
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle(
          L10n.text("Data Providers"),
          L10n.text("API keys for quotes and dividends in the macOS Keychain"))
        ForEach(QuoteAPIProvider.allCases) { provider in
          Divider()
          quoteKeyRow(provider)
        }
      }.padding(14)
    }
  }

  private var historySettings: some View {
    Panel {
      VStack(alignment: .leading, spacing: 9) {
        PanelTitle(
          title: L10n.text("Change History"),
          subtitle: L10n.text("Recent changes to the open portfolio")
        ) {
          Button {
            undo = true
          } label: {
            Label(L10n.text("Undo …"), systemImage: "arrow.uturn.backward")
          }.disabled(model.history.isEmpty)
        }.padding([.horizontal, .top], 14)
        if model.history.isEmpty {
          EmptyPanel(
            L10n.text("No Changes Yet"),
            L10n.text("Saved changes appear here."),
            symbol: "clock.arrow.circlepath")
        } else {
          SortableTable(model.history) { sort in
            TableColumn(
              L10n.text("Change"),
              sortUsing: sort.text("change", financial: true, { L10n.legacyText($0.description) })
            ) { row in
              FinancialValue(L10n.legacyText(row.description))
            }.width(min: 140)
            TableColumn(
              L10n.text("Time", key: "booking.timestamp"),
              sortUsing: sort.text("time", { $0.createdAt })
            ) { row in
              let date = ISO8601DateFormatter().date(from: row.createdAt)
              Text(
                date?.formatted(
                  .dateTime.day().month().year().hour().minute().locale(AppLanguage.current.locale))
                  ?? row.createdAt
              )
              .monospacedDigit()
            }.width(min: 114, ideal: 170)
          }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(
            height: tableHeight(model.history.count, maxHeight: 275))
        }
      }
    }
  }

  private func quoteKeyRow(_ provider: QuoteAPIProvider) -> some View {
    let configured = model.configuredQuoteProviders.contains(provider.rawValue)
    let status =
      configured
      ? L10n.text("API key configured") : L10n.text("No API key configured")
    let key = Binding(
      get: { quoteKeys[provider, default: ""] }, set: { quoteKeys[provider] = $0 })
    return ActionLine(
      symbol: "key", title: provider.title,
      detail: provider == .divvyDiary ? L10n.text("Dividend events · %@", status) : status
    ) {
      SecureField(
        L10n.text("API Key for %@", provider.title), text: key,
        prompt: Text(configured ? L10n.text("New API Key") : L10n.text("API Key"))
      )
      .labelsHidden()
      .frame(width: 148)
      .onSubmit { saveQuoteKey(for: provider) }
      Button(L10n.text("Save")) { saveQuoteKey(for: provider) }
        .accessibilityLabel(L10n.text("Save API Key for %@", provider.title))
        .disabled(WorkbenchFormat.trimmed(key.wrappedValue).isEmpty)
      if configured {
        Button(L10n.text("Remove")) {
          if model.saveQuoteAPIKey("", provider: provider) { quoteKeys[provider] = nil }
        }
        .accessibilityLabel(L10n.text("Remove API Key for %@", provider.title))
      }
    }
  }

  private func saveQuoteKey(for provider: QuoteAPIProvider) {
    let key = WorkbenchFormat.trimmed(quoteKeys[provider, default: ""])
    guard !key.isEmpty else { return }
    if model.saveQuoteAPIKey(key, provider: provider) { quoteKeys[provider] = nil }
  }

  private var rateDetail: String {
    let rates = model.document.exchangeRates ?? []
    guard !rates.isEmpty else {
      return L10n.text("No reference rates have been saved for this portfolio yet.")
    }
    let currencies = Set(rates.map(\.currency)).sorted().joined(separator: ", ")
    let dates = rates.map(\.date)
    return
      L10n.text(
        "%@ · %@ to %@", currencies, WorkbenchFormat.dayLabel(dates.min()),
        WorkbenchFormat.dayLabel(dates.max()))
  }

  private func saveCurrency() {
    let submitted = draft, expected = DocumentStamp(model)
    Task {
      guard model.requireCurrentDocument(expected) else { return }
      await submitted.save(in: model, expected: expected)
    }
  }
}
