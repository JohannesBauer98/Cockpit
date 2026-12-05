import AppContracts
import AppPresentation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

private struct PhoneLanguagePreference: View {
  var body: some View {
    let selected = AppLanguage.current
    Menu {
      Picker(L10n.text("Language"), selection: Binding(
        get: { AppLanguage.current }, set: { AppLanguage.select($0) }
      )) {
        ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
      }
    } label: {
      PhoneRow(title: L10n.text("Language"), symbol: "globe", value: selected.title, sensitive: false, next: true)
    }.accessibilityLabel(L10n.text("Language")).accessibilityValue(selected.title)
      .accessibilityIdentifier("phone.settings.language")
  }
}

struct PhoneSettings: View {
  @EnvironmentObject private var model: PhoneModel
  let push: (PhoneRoute) -> Void
  @Binding var hidden: Bool
  @Binding var showsInactiveAssets: Bool
  var previewingSave = false
  @State private var draft: SettingsDraft?
  @State private var expected: DocumentStamp?
  private var saving: Bool { previewingSave || model.session.isSavingPortfolio }

  var body: some View {
    PhoneSection(L10n.text("General", key: "phone.settings.general")) {
      PhoneCard {
        PhoneLanguagePreference()
        Divider().padding(.leading, 54)
        Link(destination: PrivacyPolicy.url) {
          PhoneRow(title: L10n.text("Privacy Policy"), symbol: "hand.raised", accessorySymbol: "arrow.up.right")
        }
        .buttonStyle(.plain)
        .accessibilityHint(L10n.text("Open in Browser"))
        .accessibilityIdentifier("phone.settings.privacy-policy")
      }
    }
    PhoneSection(L10n.text("Quotes & providers")) {
      PhoneCard {
        button(L10n.text("Update quotes"), "arrow.clockwise", .quoteRefresh,
          detail: L10n.text("Quote data for this portfolio"))
          .accessibilityIdentifier("phone.settings.quote-refresh")
        Divider().padding(.leading, 54)
        button(L10n.text("Data freshness", key: "phone.settings.dataFreshness"), "clock.badge.checkmark", .marketData,
          detail: L10n.text("Last retrievals and data status"))
          .accessibilityIdentifier("phone.settings.market-data")
        Divider().padding(.leading, 54)
        button(L10n.text("Provider API keys"), "key", .apiKeys)
          .accessibilityIdentifier("phone.settings.provider-keys")
      }
    }
    PhoneSection(L10n.text("Connected accounts")) {
      PhoneCard {
        PhonePPAccountLink(account: model.ppAccount) { push(.ppAccount) }
      }
    }
    PhoneSection(L10n.text("Display", key: "phone.settings.display")) {
      PhoneCard {
        Toggle(L10n.text("Hide Values"), isOn: $hidden).phoneControlRow()
        Toggle(L10n.text("Show Inactive Items"), isOn: $showsInactiveAssets).phoneControlRow()
      }
    }
    PhoneSection(L10n.text("Portfolio")) {
      PhoneCard {
        if let draft {
          PhoneField(label: L10n.text("Base Currency"), value: Binding(get: { draft.currency },
            set: { self.draft?.currency = $0 })).padding(13)
            .disabled(saving)
          Button(L10n.text("Save")) {
            guard let expected else { return }
            Task {
              guard model.session.requireCurrentDocument(expected),
                await draft.save(in: model.session, expected: expected)
              else { return }
              self.draft = SettingsDraft(document: model.document)
              self.expected = model.stamp
            }
          }
          .disabled(saving || draft.currency == model.document.baseCurrency)
          .phoneControlRow()
        }
        button(L10n.text("Report settings"), "slider.horizontal.3", .reportSettings)
        button(L10n.text("History"), "clock.arrow.circlepath", .history)
        if let status = model.session.linkedFileStatus {
          PhoneRow(title: L10n.text("Linked file"), detail: status, symbol: "icloud")
          if model.session.canRetryLinkedWrite {
            Button(L10n.text("Retry saving to linked file")) { model.session.retryLinkedWrite() }
              .phoneControlRow()
          }
        }
      }
    }
    PhoneSection(L10n.text("Data dates")) {
      PhoneCard {
        retrieval(L10n.text("Quotes"), activity: model.marketDataActivity.quotes)
        Divider()
        retrieval(L10n.text("Exchange Rates"), activity: model.marketDataActivity.exchangeRates)
      }
    }
    PhoneSection(L10n.text("Help")) {
      PhoneCard {
        button(L10n.text("Get started"), "questionmark.circle", .onboarding)
        PhoneRow(title: "Cockpit Portfolio", detail: L10n.text("Portfolios are stored locally."), symbol: "lock")
      }
    }
    Color.clear.frame(height: 0).onAppear {
      draft = SettingsDraft(document: model.document)
      expected = model.stamp
    }
  }

  private func retrieval(_ title: String, activity: MarketDataActivity.Retrieval) -> some View {
    let format = Date.FormatStyle(date: .abbreviated, time: .shortened).locale(WorkbenchFormat.locale)
    let checked = activity.lastChecked.map { $0.formatted(format) } ?? L10n.text("Not recorded")
    let updated = activity.lastUpdated.map { $0.formatted(format) } ?? L10n.text("Not recorded")
    return VStack(alignment: .leading, spacing: 6) {
      PhoneRow(title: title, detail: L10n.text("Last checked"), symbol: "clock", value: checked, sensitive: false)
      PhoneRow(title: L10n.text("Last downloaded change"), value: updated, sensitive: false)
      if activity.failed {
        Label(L10n.text("The last retrieval did not complete successfully."), systemImage: "exclamationmark.circle")
          .font(.footnote).foregroundStyle(.secondary).padding([.horizontal, .bottom], 13)
      }
    }
  }

  private func button(_ title: String, _ icon: String, _ route: PhoneRoute, detail: String? = nil) -> some View {
    Button { push(route) } label: { PhoneRow(title: title, detail: detail, symbol: icon, next: true) }
      .buttonStyle(.plain)
  }
}

private struct PhonePPAccountLink: View {
  @ObservedObject var account: PhonePPAccountSession
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      PhoneRow(title: "Portfolio Performance ID", detail: L10n.text(account.signedIn ? "Signed in" : "Not signed in"),
        symbol: "person.crop.circle", next: true)
    }.buttonStyle(.plain).accessibilityIdentifier("phone.settings.pp-account")
  }
}

struct PhoneHistory: View {
  @EnvironmentObject private var model: PhoneModel
  var body: some View {
    PhoneAction(title: L10n.text("Undo Last Change"), symbol: "arrow.uturn.backward") {
      Task { await model.session.moveHistoryInBackground(redo: false) }
    }.disabled(model.session.isSavingPortfolio || model.session.history.isEmpty)
    PhoneAction(title: L10n.text("Redo Change"), symbol: "arrow.uturn.forward", prominent: false) {
      Task { await model.session.moveHistoryInBackground(redo: true) }
    }.disabled(model.session.isSavingPortfolio || !model.session.redoAvailable)
    PhoneSection(L10n.text("Recent changes")) {
      if model.session.history.isEmpty { PhoneEmpty(title: L10n.text("No saved changes"), symbol: "clock") }
      else {
        PhoneCard {
          ForEach(model.session.history.reversed(), id: \.id) { change in
            PhoneRow(title: L10n.legacyText(change.description), symbol: "clock.arrow.circlepath")
          }
        }
      }
    }
  }
}

struct PhoneAPIKeys: View {
  @EnvironmentObject private var model: PhoneModel
  @State private var provider: QuoteAPIProvider = .finnhub
  @State private var input = ""
  @State private var saved = false
  @State private var deleting = false

  var body: some View {
    PhoneCard {
      Picker(L10n.text("Provider"), selection: $provider) {
        ForEach(QuoteAPIProvider.allCases) { Text($0.title).tag($0) }
      }.pickerStyle(.menu).phoneControlRow().accessibilityIdentifier("phone.keys.provider")
      Divider()
      PhoneRow(title: saved ? L10n.text("API key saved") : L10n.text("No API key saved"),
        symbol: saved ? "key.fill" : "key")
      SecureField(L10n.text("API key"), text: $input).textFieldStyle(.roundedBorder)
        .padding([.horizontal, .bottom], 13)
    }
    PhoneAction(title: L10n.text("Save API key"), symbol: "checkmark") {
      update(input)
    }.disabled(WorkbenchFormat.trimmed(input).isEmpty)
    PhoneAction(title: L10n.text("Remove API key"), symbol: "trash", prominent: false) { deleting = true }
      .disabled(!saved)
      .confirmationDialog(L10n.text("Remove the saved API key?"), isPresented: $deleting, titleVisibility: .visible) {
        Button(L10n.text("Remove API key"), role: .destructive) { update("") }
      }
      .onAppear(perform: readStatus)
      .onChange(of: provider) { input = ""; readStatus() }
  }
  private func readStatus() {
    saved = model.isPreview ? false : QuoteAPIKeyStore.contains(provider)
  }
  private func update(_ value: String) {
    guard !model.isPreview else { return }
    do {
      try QuoteAPIKeyStore.save(value, for: provider)
      input = ""
      readStatus()
    } catch { model.error = error.localizedDescription }
  }
}
