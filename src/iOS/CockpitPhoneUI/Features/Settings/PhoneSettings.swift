import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

private enum PhoneSettingsStyle {
  static let iconSize: CGFloat = 29
  static let iconColumn: CGFloat = 34
  static let rowHorizontalInset: CGFloat = 13
  static let rowSpacing: CGFloat = 12
  static let dividerLeadingInset = rowHorizontalInset + iconColumn + rowSpacing

  static var primaryFont: Font { .body }
  static var secondaryFont: Font { .subheadline }
  static var sectionFont: Font { .footnote.weight(.semibold) }
  static var iconFont: Font { .body.weight(.semibold) }
  static var accessoryFont: Font { .footnote.weight(.semibold) }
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
        .font(PhoneSettingsStyle.sectionFont)
        .foregroundStyle(.secondary)
        .textCase(.uppercase)
        .accessibilityAddTraits(.isHeader)
        .padding(.horizontal, PhoneSettingsStyle.rowHorizontalInset)
      content
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

private struct PhoneSettingsDivider: View {
  var alignsWithIcon = true

  var body: some View {
    Divider().padding(.leading, alignsWithIcon ? PhoneSettingsStyle.dividerLeadingInset : 0)
  }
}

private struct PhoneSettingsRow: View {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.dynamicTypeSize) private var typeSize
  let title: String
  var detail: String? = nil
  var symbol: String? = nil
  var value: String? = nil
  var sensitive = true
  var next = false
  var accessorySymbol: String? = nil
  var isValueLoading = false

  var body: some View {
    HStack(alignment: .center, spacing: PhoneSettingsStyle.rowSpacing) {
      if let symbol {
        leadingSymbol(symbol)
      }
      textContent
      if let accessory = accessorySymbol ?? (next ? "chevron.right" : nil) {
        Image(systemName: accessory)
          .font(PhoneSettingsStyle.accessoryFont)
          .foregroundStyle(.tertiary)
          .frame(minWidth: 12)
          .accessibilityHidden(true)
      }
    }
    .padding(.horizontal, PhoneSettingsStyle.rowHorizontalInset)
    .padding(.vertical, 7)
    .frame(minHeight: 50)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }

  private var textContent: some View {
    Group {
      if typeSize.isAccessibilitySize, value != nil || isValueLoading {
        VStack(alignment: .leading, spacing: 4) {
          titleAndDetail
          valueSlot
        }
      } else {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          titleAndDetail
            .layoutPriority(1)
          Spacer(minLength: 4)
          valueSlot
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var titleAndDetail: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(title)
        .font(PhoneSettingsStyle.primaryFont)
        .fixedSize(horizontal: false, vertical: true)
      if let detail {
        Text(detail)
          .font(PhoneSettingsStyle.secondaryFont)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  @ViewBuilder private var valueSlot: some View {
    if isValueLoading || value != nil {
      LoadingValueLabel(isLoading: isValueLoading, width: 68, height: 9,
        loadingLabel: L10n.text("Calculating…")) {
        rowValue(value ?? "—")
      }
      .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func rowValue(_ value: String) -> some View {
    Group {
      if sensitive { FinancialValue(value) }
      else { Text(value) }
    }
    .font(PhoneSettingsStyle.secondaryFont)
    .foregroundStyle(.secondary)
    .multilineTextAlignment(.trailing)
    .monospacedDigit()
  }

  private func leadingSymbol(_ symbol: String) -> some View {
    Image(systemName: symbol)
      .font(PhoneSettingsStyle.iconFont)
      .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
      .symbolRenderingMode(.monochrome)
      .foregroundStyle(PhoneTheme.accent(scheme))
      .frame(width: PhoneSettingsStyle.iconSize, height: PhoneSettingsStyle.iconSize)
      .background(PhoneTheme.accent(scheme).opacity(0.11), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
      .frame(width: PhoneSettingsStyle.iconColumn)
      .accessibilityHidden(true)
  }
}

private struct PhoneSettingsToggleRow: View {
  let title: String
  @Binding var isOn: Bool

  var body: some View {
    Toggle(isOn: $isOn) {
      Text(title)
        .font(PhoneSettingsStyle.primaryFont)
        .fixedSize(horizontal: false, vertical: true)
    }
    .toggleStyle(.switch)
    .padding(.horizontal, PhoneSettingsStyle.rowHorizontalInset)
    .padding(.vertical, 6)
    .frame(minHeight: 50)
  }
}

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
      PhoneSettingsRow(title: L10n.text("Language"), symbol: "globe", value: selected.title,
        sensitive: false, next: true)
    }.accessibilityLabel(L10n.text("Language")).accessibilityValue(selected.title)
      .accessibilityIdentifier("phone.settings.language")
  }
}

struct PhonePrivacyPolicyLink: View {
  var body: some View {
    Link(destination: PrivacyPolicy.url) {
      PhoneSettingsRow(title: L10n.text("Privacy Policy"), symbol: "hand.raised", accessorySymbol: "arrow.up.right")
    }
    .buttonStyle(.plain)
    .accessibilityHint(L10n.text("Open in Browser"))
    .accessibilityIdentifier("phone.settings.privacy-policy")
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
        PhoneSettingsToggleRow(title: L10n.text("Hide Values"), isOn: $hidden)
        PhoneSettingsDivider(alignsWithIcon: false)
        PhoneSettingsToggleRow(title: L10n.text("Show Inactive Items"), isOn: $showsInactiveAssets)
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
          PhoneSettingsDivider(alignsWithIcon: false)
        }
        button(L10n.text("Report settings"), "slider.horizontal.3", .settingsReportSettings)
        PhoneSettingsDivider()
        button(L10n.text("History"), "clock.arrow.circlepath", .history)
        if let status = model.session.linkedFileStatus {
          PhoneSettingsDivider()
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
        PhoneSettingsDivider(alignsWithIcon: false)
        retrieval(L10n.text("Exchange Rates"), activity: model.marketDataActivity.exchangeRates)
      }
    }
    PhoneSettingsSection(L10n.text("Help")) {
      PhoneCard {
        button(L10n.text("Get started"), "questionmark.circle", .onboarding)
        PhoneSettingsDivider()
        PhoneSettingsRow(title: "Cockpit Portfolio", detail: L10n.text("Portfolios are stored locally."), symbol: "lock")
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
      PhoneSettingsRow(title: title, detail: L10n.text("Last checked"), symbol: "clock", value: checked, sensitive: false)
      PhoneSettingsRow(title: L10n.text("Last downloaded change"), value: updated, sensitive: false)
      if activity.failed {
        Label(L10n.text("The last retrieval did not complete successfully."), systemImage: "exclamationmark.circle")
          .font(.footnote)
          .foregroundStyle(.secondary)
          .padding(.horizontal, PhoneSettingsStyle.rowHorizontalInset)
          .padding(.bottom, 13)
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
      PhoneSettingsRow(title: "Portfolio Performance ID", detail: L10n.text(account.signedIn ? "Signed in" : "Not signed in"),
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
