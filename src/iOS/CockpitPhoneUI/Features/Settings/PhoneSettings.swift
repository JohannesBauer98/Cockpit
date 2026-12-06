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
      PhoneSettingsRow(title: L10n.text("Language"), symbol: "globe", value: selected.title, next: true)
    }.accessibilityLabel(L10n.text("Language")).accessibilityValue(selected.title)
      .accessibilityIdentifier("phone.settings.language")
  }
}

private enum PhoneSettingsMetrics {
  static let rowHorizontalInset: CGFloat = 13
  static let rowVerticalInset: CGFloat = 8
  static let iconSize: CGFloat = 30
  static let iconColumnWidth: CGFloat = 34
  static let accessoryWidth: CGFloat = 16
  static let dividerLeading: CGFloat = rowHorizontalInset + iconColumnWidth + 10
}

private struct PhoneSettingsSection<Content: View>: View {
  let title: String
  let content: Content

  init(_ title: String, @ViewBuilder content: () -> Content) {
    self.title = title
    self.content = content()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.secondary)
        .accessibilityAddTraits(.isHeader)
      content
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

private struct PhoneSettingsDivider: View {
  var body: some View {
    Divider().padding(.leading, PhoneSettingsMetrics.dividerLeading)
  }
}

private struct PhoneSettingsIcon: View {
  @Environment(\.colorScheme) private var scheme
  let symbol: String

  var body: some View {
    Image(systemName: symbol)
      .font(.system(.subheadline, weight: .semibold))
      .foregroundStyle(PhoneTheme.accent(scheme))
      .frame(width: PhoneSettingsMetrics.iconSize, height: PhoneSettingsMetrics.iconSize)
      .background(PhoneTheme.accent(scheme).opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
      .frame(width: PhoneSettingsMetrics.iconColumnWidth)
      .accessibilityHidden(true)
  }
}

private struct PhoneSettingsRow: View {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.dynamicTypeSize) private var typeSize
  let title: String
  var detail: String? = nil
  var symbol: String? = nil
  var value: String? = nil
  var sensitive = false
  var next = false
  var accessorySymbol: String? = nil

  var body: some View {
    HStack(alignment: .top, spacing: 10) {
      if let symbol {
        PhoneSettingsIcon(symbol: symbol)
      }
      VStack(alignment: .leading, spacing: 4) {
        Text(title)
          .font(.body)
          .foregroundStyle(.primary)
          .fixedSize(horizontal: false, vertical: true)
        if let detail {
          Text(detail)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        if typeSize.isAccessibilitySize, value != nil {
          valueText
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if !typeSize.isAccessibilitySize, value != nil {
        valueText
          .multilineTextAlignment(.trailing)
          .frame(maxWidth: 145, alignment: .trailing)
      }
      if let accessory = accessorySymbol ?? (next ? "chevron.right" : nil) {
        Image(systemName: accessory)
          .font(.system(.footnote, weight: .semibold))
          .foregroundStyle(accessory == "arrow.up.right" ? PhoneTheme.accent(scheme) : Color.secondary)
          .frame(width: PhoneSettingsMetrics.accessoryWidth, minHeight: PhoneSettingsMetrics.iconSize)
          .accessibilityHidden(true)
      }
    }
    .padding(.horizontal, PhoneSettingsMetrics.rowHorizontalInset)
    .padding(.vertical, PhoneSettingsMetrics.rowVerticalInset)
    .frame(minHeight: PhoneControlMetrics.touchSize)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }

  private var valueText: some View {
    Group {
      if sensitive { FinancialValue(value ?? "") }
      else { Text(value ?? "") }
    }
    .font(.body)
    .foregroundStyle(.secondary)
    .lineLimit(nil)
    .fixedSize(horizontal: false, vertical: true)
  }
}

private struct PhoneSettingsToggleRow: View {
  let title: String
  let symbol: String
  @Binding var isOn: Bool

  var body: some View {
    Toggle(isOn: $isOn) {
      HStack(alignment: .top, spacing: 10) {
        PhoneSettingsIcon(symbol: symbol)
        Text(title)
          .font(.body)
          .foregroundStyle(.primary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .toggleStyle(.switch)
    .padding(.horizontal, PhoneSettingsMetrics.rowHorizontalInset)
    .padding(.vertical, PhoneSettingsMetrics.rowVerticalInset)
    .frame(minHeight: PhoneControlMetrics.touchSize)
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
    PhoneSettingsSection(L10n.text("General", key: "phone.settings.general")) {
      PhoneCard {
        PhoneLanguagePreference()
        PhoneSettingsDivider()
        Link(destination: PrivacyPolicy.url) {
          PhoneSettingsRow(title: L10n.text("Privacy Policy"), symbol: "hand.raised",
            accessorySymbol: "arrow.up.right")
        }
        .buttonStyle(.plain)
        .accessibilityHint(L10n.text("Open in Browser"))
        .accessibilityIdentifier("phone.settings.privacy-policy")
      }
    }
    PhoneSettingsSection(L10n.text("Quotes & providers")) {
      PhoneCard {
        button(L10n.text("Update quotes"), "arrow.clockwise", .quoteRefresh,
          detail: L10n.text("Quote data for this portfolio"))
          .accessibilityIdentifier("phone.settings.quote-refresh")
        PhoneSettingsDivider()
        button(L10n.text("Data freshness", key: "phone.settings.dataFreshness"), "clock.badge.checkmark", .marketData,
          detail: L10n.text("Last retrievals and data status"))
          .accessibilityIdentifier("phone.settings.market-data")
        PhoneSettingsDivider()
        button(L10n.text("Provider API keys"), "key", .apiKeys)
          .accessibilityIdentifier("phone.settings.provider-keys")
      }
    }
    PhoneSettingsSection(L10n.text("Connected accounts")) {
      PhoneCard {
        PhonePPAccountLink(account: model.ppAccount) { push(.ppAccount) }
      }
    }
    PhoneSettingsSection(L10n.text("Display", key: "phone.settings.display")) {
      PhoneCard {
        PhoneSettingsToggleRow(title: L10n.text("Hide Values"), symbol: "eye.slash", isOn: $hidden)
        PhoneSettingsDivider()
        PhoneSettingsToggleRow(title: L10n.text("Show Inactive Items"), symbol: "archivebox",
          isOn: $showsInactiveAssets)
      }
    }
    PhoneSettingsSection(L10n.text("Portfolio")) {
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
          PhoneSettingsRow(title: L10n.text("Linked file"), detail: status, symbol: "icloud")
          if model.session.canRetryLinkedWrite {
            Button(L10n.text("Retry saving to linked file")) { model.session.retryLinkedWrite() }
              .phoneControlRow()
          }
        }
      }
    }
    PhoneSettingsSection(L10n.text("Data dates")) {
      PhoneCard {
        retrieval(L10n.text("Quotes"), activity: model.marketDataActivity.quotes)
        Divider()
        retrieval(L10n.text("Exchange Rates"), activity: model.marketDataActivity.exchangeRates)
      }
    }
    PhoneSettingsSection(L10n.text("Help")) {
      PhoneCard {
        button(L10n.text("Get started"), "questionmark.circle", .onboarding)
        PhoneSettingsRow(title: "Cockpit Portfolio", detail: L10n.text("Portfolios are stored locally."),
          symbol: "lock")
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
      PhoneSettingsRow(title: title, detail: L10n.text("Last checked"), symbol: "clock", value: checked)
      PhoneSettingsRow(title: L10n.text("Last downloaded change"), value: updated)
      if activity.failed {
        Label(L10n.text("The last retrieval did not complete successfully."), systemImage: "exclamationmark.circle")
          .font(.footnote).foregroundStyle(.secondary).padding([.horizontal, .bottom], 13)
      }
    }
  }

  private func button(_ title: String, _ icon: String, _ route: PhoneRoute, detail: String? = nil) -> some View {
    Button { push(route) } label: { PhoneSettingsRow(title: title, detail: detail, symbol: icon, next: true) }
      .buttonStyle(.plain)
  }
}

private struct PhonePPAccountLink: View {
  @ObservedObject var account: PhonePPAccountSession
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      PhoneSettingsRow(title: "Portfolio Performance ID",
        detail: L10n.text(account.signedIn ? "Signed in" : "Not signed in"),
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
