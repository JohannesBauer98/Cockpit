import AppContracts
import AppPresentation
import PortfolioCore
import PortfolioIO
import SwiftUI

struct PhoneImportDestinations: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.hidesFinancialValues) private var hidden
  @AppStorage("bookingCSVPresetsV1") private var storedPresets = Data()
  @Binding var options: PhoneImportOptions
  @Binding var flexTargets: [String: PhoneFlexTarget]
  @State private var editingColumns = false
  @State private var presetName = ""
  let kind: PhoneImportKind
  let contextualLedger: LedgerDetailTarget?
  let choose: () -> Void

  private var accounts: [Account] { model.document.accounts.filter { $0.retired != true } }
  private var portfolios: [Portfolio] { model.document.portfolios.filter { $0.retired != true } }
  private var isNamed: Bool { kind == .csv && options.namedDestinations }
  private var flex: PhoneFlexDraft? { kind == .flex ? model.flexDraft : nil }
  private var accountCurrency: String? { accounts.first { $0.id == options.account }?.currency }

  var body: some View {
    if hidden {
      FinancialPrivacyNotice(minHeight: 80)
    } else {
      PhoneCard { PhoneRow(title: kind.title, detail: flex?.filename, symbol: kind.symbol) }
      if kind == .flex {
        PhoneAction(title: L10n.text(flex == nil ? "Choose files" : "Choose a different file"),
          symbol: "folder", prominent: flex == nil, action: choose)
          .accessibilityIdentifier("phone.flex.choose")
          .disabled(model.analyzing)
      }
      if let flex, !flex.sources.isEmpty {
        flexDestinations(flex)
      } else if kind != .flex || flex != nil {
        standardDestinations
      }
      if kind.allowsMapping { csvOptions }
      if let flex {
        PhoneAction(title: L10n.text("Create preview"), symbol: "doc.text.magnifyingglass") {
          model.previewFlex(options: options, mapping: flexTargets)
        }.accessibilityIdentifier("phone.flex.preview")
          .disabled(model.analyzing || !hasTargets || model.stamp != flex.stamp)
      } else if kind != .flex {
        PhoneAction(title: L10n.text("Choose files"), symbol: "folder", action: choose)
          .accessibilityIdentifier("phone.import.choose")
          .disabled(model.analyzing || !hasTargets)
      }
    }
    if model.analyzing { ProgressView(L10n.text("Preparing preview…")).frame(maxWidth: .infinity) }
  }

  private var cashTargetLocked: Bool {
    if case .account = contextualLedger { return true }
    return false
  }

  private var portfolioTargetLocked: Bool {
    if case .portfolio = contextualLedger { return true }
    return false
  }

  private var hasTargets: Bool {
    if let flex, !flex.sources.isEmpty {
      let chosen = flex.sources.flatMap { source in source.currencies.map { flexTargets[source.id]?.accounts[$0] ?? "" } }
      let depots = flexTargets.values.map(\.portfolio).filter { !$0.isEmpty }
      return !chosen.contains("") && Set(chosen).count == chosen.count && Set(depots).count == depots.count
    }
    if isNamed { return true }
    if kind == .quotes { return !options.security.isEmpty }
    if kind == .positions && options.portfolio.isEmpty { return false }
    if kind == .csv {
      switch options.transferMode {
      case .account: return !options.account.isEmpty && !options.secondaryAccount.isEmpty
      case .portfolio: return !options.portfolio.isEmpty && !options.secondaryPortfolio.isEmpty
      case .none: return !options.account.isEmpty || !options.portfolio.isEmpty
      }
    }
    return !kind.usesDestinations || !options.account.isEmpty
  }

  @ViewBuilder private var standardDestinations: some View {
    if kind.usesDestinations || kind == .quotes {
      PhoneSection(L10n.text("Import destinations")) {
        PhoneCard {
          if kind == .csv && contextualLedger == nil {
            Toggle(L10n.text("Use account and portfolio names from each CSV row"), isOn: $options.namedDestinations)
              .phoneControlRow()
          }
          if kind.usesDestinations && !isNamed {
            accountPicker(L10n.text("Cash account"), selection: $options.account, rows: accounts)
              .accessibilityIdentifier("phone.import.account")
              .disabled(cashTargetLocked)
            portfolioPicker(L10n.text("Securities account"), selection: $options.portfolio, rows: portfolios)
              .disabled(portfolioTargetLocked)
            if kind == .csv {
              Picker(L10n.text("Transfers"), selection: $options.transferMode) {
                ForEach(BookingCSVTransferMode.allCases) { Text($0.title).tag($0) }
              }.phoneControlRow()
              if options.transferMode == .account {
                accountPicker(L10n.text("Counter account"), selection: $options.secondaryAccount,
                  rows: accounts.filter { $0.id != options.account })
              } else if options.transferMode == .portfolio {
                portfolioPicker(L10n.text("Counter portfolio"), selection: $options.secondaryPortfolio,
                  rows: portfolios.filter { $0.id != options.portfolio })
              }
            }
            if let accountCurrency, kind == .pdf || kind == .flex {
              ForEach(Set(accounts.map(\.currency)).subtracting([accountCurrency]).sorted(), id: \.self) { code in
                accountPicker(L10n.text("Cash account for %@", code),
                  selection: Binding(get: { options.currencyAccounts[code] ?? "" },
                    set: { options.currencyAccounts[code] = $0 }),
                  rows: accounts.filter { $0.currency == code })
              }
              if kind == .pdf {
                accountPicker(L10n.text("Counter account"), selection: $options.pdfCounterpart,
                  rows: accounts.filter { $0.currency == accountCurrency && $0.id != options.account })
                  .accessibilityIdentifier("phone.import.pdf-counterpart")
              }
            }
          }
          if kind == .quotes {
            Picker(L10n.text("Security"), selection: $options.security) {
              Text(L10n.text("None")).tag("")
              ForEach(model.document.securities) { Text($0.name).tag($0.id) }
            }.pickerStyle(.menu).phoneControlRow().accessibilityIdentifier("phone.import.quote-security")
          }
        }
      }
    }
  }

  private func flexDestinations(_ draft: PhoneFlexDraft) -> some View {
    ForEach(draft.sources) { source in
      PhoneSection(L10n.text("Source account %@", source.id)) {
        PhoneCard {
          ForEach(source.currencies, id: \.self) { code in
            let matching = accounts.filter { $0.currency == code }
            accountPicker(L10n.text("Cash account for %@", code), selection: Binding(
              get: { flexTargets[source.id]?.accounts[code] ?? "" },
              set: { flexTargets[source.id, default: PhoneFlexTarget()].accounts[code] = $0 }),
              rows: matching)
              .accessibilityIdentifier("phone.flex.\(source.id).\(code)")
            if matching.isEmpty {
              Text(L10n.text("Create a cash account in %@ before importing.", code))
                .font(.caption).padding(.horizontal, 13)
            }
          }
          portfolioPicker(L10n.text("Securities account"), selection: Binding(
            get: { flexTargets[source.id]?.portfolio ?? "" },
            set: { flexTargets[source.id, default: PhoneFlexTarget()].portfolio = $0 }), rows: portfolios)
        }
      }
    }
  }

  private func accountPicker(_ title: String, selection: Binding<String>, rows: [Account]) -> some View {
    Picker(title, selection: selection) {
      Text(L10n.text("None")).tag("")
      ForEach(rows) { Text("\($0.name) · \($0.currency)").tag($0.id) }
    }.phoneControlRow()
  }

  private func portfolioPicker(_ title: String, selection: Binding<String>, rows: [Portfolio]) -> some View {
    Picker(title, selection: selection) {
      Text(L10n.text("None")).tag("")
      ForEach(rows) { Text($0.name).tag($0.id) }
    }.phoneControlRow()
  }

  private var fields: [(String, String)] {
    switch kind {
    case .csv: csvColumns
    case .positions: positionCSVFields
    case .securities: securityCSVFields(in: model.document)
    case .quotes: [("date", "Datum"), ("quote", "Kurs")]
    default: []
    }
  }

  private var csvOptions: some View {
    PhoneCard {
      DisclosureGroup(isExpanded: $editingColumns) {
        Picker(L10n.text("Field separator"), selection: $options.delimiter) {
          Text(L10n.text("Automatic")).tag("")
          Text(L10n.text("Semicolon")).tag(";")
          Text(L10n.text("Comma")).tag(",")
          Text(L10n.text("Tab")).tag("\t")
        }
        Picker(L10n.text("Decimal separator"), selection: $options.decimal) {
          Text(L10n.text("Automatic")).tag("")
          Text(L10n.text("Comma")).tag(",")
          Text(L10n.text("Dot")).tag(".")
        }
        if kind == .csv { presets }
        Text(L10n.text("Enter the source column headers. Empty fields use the importer defaults."))
          .font(.caption).foregroundStyle(.secondary)
          .padding(.vertical, 6)
        ForEach(fields, id: \.0) { key, title in
          let label = key.hasPrefix("attribute:") ? title : L10n.legacyText(title)
          VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption)
            TextField(label, text: Binding(get: { options.columns[key] ?? "" }, set: { options.columns[key] = $0 }),
              prompt: Text(title))
              .textFieldStyle(.roundedBorder)
              .submitLabel(.done)
              .accessibilityIdentifier("phone.import.column.\(key)")
          }.padding(.bottom, 6)
        }
      } label: {
        Text(L10n.text("CSV columns and separators"))
          .accessibilityIdentifier("phone.import.columns")
      }.padding(.horizontal, 13).padding(.vertical, 7)
    }
  }

  private var presets: some View {
    let presets = (try? JSONDecoder().decode([String: BookingCSVColumnPreset].self, from: storedPresets)) ?? [:]
    let trimmed = WorkbenchFormat.trimmed(presetName)
    return VStack(alignment: .leading, spacing: 8) {
      if !presets.isEmpty {
        Menu(L10n.text("Load preset")) {
          ForEach(presets.keys.sorted(), id: \.self) { name in
            Button(name) {
              guard let preset = presets[name] else { return }
              options.columns = preset.columns
              options.delimiter = preset.delimiter
              options.decimal = preset.decimal
              presetName = name
            }
          }
        }
      }
      PhoneField(label: L10n.text("Preset name"), value: $presetName)
      HStack {
        Button(L10n.text("Save preset")) {
          var next = presets
          next[trimmed] = options.preset
          if let encoded = try? JSONEncoder().encode(next) { storedPresets = encoded }
        }.disabled(trimmed.isEmpty)
        if presets[trimmed] != nil {
          Button(L10n.text("Delete preset"), role: .destructive) {
            var next = presets
            next.removeValue(forKey: trimmed)
            if let encoded = try? JSONEncoder().encode(next) { storedPresets = encoded }
            presetName = ""
          }
        }
      }.buttonStyle(.bordered)
    }
  }
}
