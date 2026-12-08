import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import SwiftUI

package struct TransactionEditor: View {
  private enum EntryField: Hashable { case shares, amount }

  package let row: PortfolioCore.Transaction?
  private let copyDraft: BookingCopyDraft?
  private let linkedTransfer: PortfolioCore.Transaction?
  private let linkedTrade: PortfolioCore.Transaction?
  @ObservedObject package var model: FeatureModel
  package let session: EditorSession
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
  @FocusState private var entryFocus: EntryField?
  @State private var ownerType: String
  @State private var ownerId: String
  @State private var type: String
  @State private var date: Date
  @State private var time: String
  @State private var amount: String
  @State private var currency: String
  @State private var shares: String
  @State private var securityId: String
  @State private var note: String
  @State private var peer: String
  @State private var target = ""
  @State private var targetAmount: String
  @State private var fee: String
  @State private var tax: String
  @State private var foreignGross: ForeignGrossDraft
  @State private var exDate: DividendExDateDraft
  @State private var error: String?
  @State private var deleting = false
  @State private var saving = false
  @State private var trade = BookingTradeDraft()
  @State private var continuationSession: EditorSession?
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues

  package init(
    row: PortfolioCore.Transaction?, context: BookingContext?, session: EditorSession,
    model: FeatureModel,
    copyDraft: BookingCopyDraft? = nil, initialDraft: BookingEditorDraft? = nil
  ) {
    let initialDraft = row == nil && copyDraft == nil ? initialDraft : nil
    _trade = State(
      initialValue: BookingTradeDraft(
        quote: initialDraft?.quote ?? "", calculatesFromQuote: row == nil))
    self.row = row
    self.model = model
    self.session = session
    self.copyDraft = copyDraft
    let linkedTransfer = BookingSettlementDraft.counterpart(of: row, in: model.document)
    self.linkedTransfer = linkedTransfer
    let linkedTrade = BookingSettlementDraft.tradeCounterpart(of: row, in: model.document)
    self.linkedTrade = linkedTrade
    let defaults = BookingDefaults(model.document, context: context)
    let seed = row ?? copyDraft?.source
    _ownerType = State(initialValue: seed?.ownerType ?? defaults.ownerType)
    let copyAccount = copyDraft.flatMap { draft in
      AssetVisibility.active.accounts(in: model.document).first {
        $0.id == draft.source.ownerId && $0.currency == draft.source.currency
      }
    }
    _ownerId = State(
      initialValue: row?.ownerId ?? (copyDraft != nil ? copyAccount?.id ?? "" : defaults.ownerId))
    _type = State(initialValue: seed?.type ?? defaults.type)
    _date = State(initialValue: WorkbenchFormat.day(seed?.date ?? initialDraft?.date) ?? Date())
    _exDate = State(initialValue: DividendExDateDraft(row?.exDate))
    _time = State(
      initialValue: seed.map { WorkbenchFormat.transactionTime($0.date) } ?? initialDraft?.time
        ?? "")
    _amount = State(initialValue: seed?.amount ?? "")
    _currency = State(initialValue: seed?.currency ?? defaults.currency)
    _shares = State(initialValue: row?.shares ?? initialDraft?.shares ?? "")
    _securityId = State(initialValue: row?.securityId ?? defaults.securityId)
    _note = State(initialValue: seed?.note ?? "")
    _peer = State(initialValue: linkedTrade?.ownerId ?? defaults.peerAccountId)
    _targetAmount = State(initialValue: linkedTransfer?.amount ?? "")
    _fee = State(
      initialValue: row?.units.first(where: { $0.type == "FEE" })?.amount ?? initialDraft?.fees
        ?? "")
    _tax = State(
      initialValue: row?.units.first(where: { $0.type == "TAX" })?.amount ?? initialDraft?.taxes
        ?? "")
    let originalSecurity = model.document.securities.first { $0.id == row?.securityId }
    let originalPair = row.flatMap {
      ForeignGrossDraft.pair(
        type: $0.type, securityCurrency: originalSecurity?.currency, bookingCurrency: $0.currency)
    }
    _foreignGross = State(initialValue: ForeignGrossDraft(original: row, pair: originalPair))
  }

  private var document: PortfolioDocument { model.document }
  private var activeAccounts: [Account] { AssetVisibility.active.accounts(in: document) }
  private var activePortfolios: [Portfolio] { AssetVisibility.active.portfolios(in: document) }
  private var isPortfolio: Bool { ownerType == "portfolio" }
  private var isTrade: Bool { isPortfolio && ["BUY", "SELL"].contains(type) }
  private var canEditOwnerAssignment: Bool {
    guard let row, row.ownerType == "portfolio" else { return false }
    if isTrade { return linkedTrade != nil }
    return row.crossEntryId == nil && ["DELIVERY_INBOUND", "DELIVERY_OUTBOUND"].contains(row.type)
  }
  private var canEditReferenceAccountAssignment: Bool {
    row != nil && isTrade && linkedTrade != nil
  }
  private var includesSecurity: Bool {
    isPortfolio || type == "DIVIDENDS" || row?.securityId != nil
  }
  private var showUnits: Bool {
    BookingSettlementDraft.showsCharges(type: type, portfolio: isPortfolio, original: row)
  }
  private var editableUnits: Bool { BookingSettlementDraft.editableCharges(row) }
  private var isSimpleCashEntry: Bool {
    !includesSecurity && !showUnits && type != "TRANSFER_OUT"
      && linkedTransfer == nil && foreignPair == nil
  }
  private var foreignPair: CurrencyPair? {
    ForeignGrossDraft.pair(
      type: type, securityCurrency: document.securities.first { $0.id == securityId }?.currency,
      bookingCurrency: currency)
  }
  private var targetCurrency: String? {
    linkedTransfer?.currency ?? document.accounts.first { $0.id == target }?.currency
  }
  private var referenceAccountChoices: [Account] {
    let retained = row == nil ? "" : linkedTrade?.ownerId ?? peer
    return document.accounts.filter { $0.retired != true || $0.id == retained }
  }

  private var effectiveSession: EditorSession { continuationSession ?? session }
  private var selectedSecurity: Security? { document.securities.first { $0.id == securityId } }
  private var usesQuote: Bool { isTrade && trade.calculatesFromQuote && editableUnits }
  private var calculation: TradeCalculation? { try? calculatedTrade() }
  private func calculatedTrade() throws -> TradeCalculation {
    try trade.calculate(
      type: type, shares: shares, fees: fee, taxes: tax,
      rate: foreignPair == nil ? nil : foreignGross.rate)
  }
  private var validationMessage: String? {
    guard effectiveSession.document == DocumentStamp(model), model.databaseReady else {
      return L10n.text(
        "The portfolio has changed since this draft was opened. Close the draft and reopen the editor."
      )
    }
    do {
      _ = try prepareBooking()
      return nil
    } catch { return error.localizedDescription }
  }

  package var body: some View {
    BookingEditorLayout(
      title: copyDraft != nil
        ? L10n.text("Duplicate Transaction")
        : row != nil
          ? L10n.text("Edit transaction")
          : isTrade
            ? (type == "BUY" ? L10n.text("Record purchase") : L10n.text("Record sale"))
            : L10n.text("Record Transaction"),
      subtitle: isTrade
        ? L10n.text("Security trade and account settlement at a glance.")
        : L10n.text("Add a transaction to your portfolio."),
      validation: validationMessage, error: error,
      actionTitle: copyDraft == nil ? L10n.text("Save") : L10n.text("Save as New Transaction"),
      cancel: { dismiss() }, submit: { save() },
      submitAndNew: row == nil && copyDraft == nil ? { save(andNew: true) } : nil,
      contentHeight: isTrade
        ? 600 : (isPortfolio || type == "DIVIDENDS" || type == "TRANSFER_OUT") ? 500 : 380,
      width: isSimpleCashEntry ? 620 : (isPortfolio || type == "DIVIDENDS") ? 900 : 760
    ) {
      VStack(alignment: .leading, spacing: 18) {
        HStack(alignment: .top, spacing: 24) {
          BookingField(L10n.text("Scope")) {
            Picker(L10n.text("Scope"), selection: $ownerType) {
              Text(L10n.text("Account")).tag("account")
              Text(L10n.text("Portfolio")).tag("portfolio")
            }.pickerStyle(.segmented).disabled(row != nil || copyDraft != nil)
          }
          BookingField(L10n.text("Transaction type")) {
            Picker(L10n.text("Transaction type"), selection: $type) {
              let choices =
                copyDraft != nil
                ? BookingCopyDraft.types
                : isPortfolio ? portfolioBookingTypes : accountBookingTypes
              if !choices.contains(type) { Text(bookingLabel(type)).tag(type) }
              ForEach(choices, id: \.self) { Text(bookingLabel($0)).tag($0) }
            }.disabled(row != nil)
          }
        }
        if isSimpleCashEntry {
          BookingCard(L10n.text("Transaction details")) {
            detailFields
            HStack(alignment: .top, spacing: 16) { settlementFields }
          }
        } else {
          HStack(alignment: .top, spacing: 18) {
            BookingCard(L10n.text("Transaction details")) { detailFields }
            BookingCard(L10n.text("Settlement")) { settlementFields }
              .frame(width: 305)
          }
        }
        BookingField(L10n.text("Note · Optional")) {
          TextField(L10n.text("Add a note to the transaction …"), text: $note, axis: .vertical)
            .accessibilityLabel(L10n.text("Note"))
            .lineLimit(1...3)
        }
        if row != nil {
          Button(L10n.text("Delete Transaction …"), role: .destructive) { deleting = true }
        }
      }
    }
    .onAppear { entryFocus = usesQuote ? .shares : .amount }
    .onChange(of: ownerType) { _, value in
      type = value == "portfolio" ? "BUY" : "DEPOSIT"
      let selected =
        (value == "portfolio" ? activePortfolios.first?.id : activeAccounts.first?.id)
        ?? ""
      if ownerId == selected { updateOwnerDefaults(selected) }
      ownerId = selected
    }
    .onChange(of: ownerId) { _, value in
      if row == nil { updateOwnerDefaults(value) }
    }
    .onChange(of: peer) { _, value in
      if row == nil, let account = document.accounts.first(where: { $0.id == value }) {
        currency = account.currency
      }
    }
    .onChange(of: type) { _, _ in error = nil }
    .onChange(of: trade.calculatesFromQuote) { wasCalculating, calculating in
      if wasCalculating && !calculating, let result = try? calculatedTrade() {
        amount = result.total
        if foreignPair != nil { foreignGross.amount = result.gross }
      }
    }
    .onChange(of: foreignPair) { _, value in
      foreignGross = ForeignGrossDraft(original: row, pair: value)
    }
    .confirmationDialog(
      L10n.text("Delete Transaction?"), isPresented: $deleting, titleVisibility: .visible
    ) {
      Button(L10n.text("Delete Permanently"), role: .destructive, action: remove)
      Button(L10n.text("Cancel"), role: .cancel) {}
    } message: {
      Text(
        row?.crossEntryId == nil
          ? L10n.text("The transaction will be removed from the portfolio.")
          : L10n.text("The transaction and its counter transaction will be removed."))
    }
  }

  private func positiveInput(_ text: String) -> Bool {
    guard let normalized = try? WorkbenchFormat.localizedDecimal(text, label: ""),
      let value = WorkbenchFormat.decimal(normalized)
    else { return false }
    return value > 0
  }

  @ViewBuilder private var detailFields: some View {
    let labels = BookingImportLabels(document)
    if includesSecurity {
      BookingField(L10n.text("Security")) {
        Picker(L10n.text("Security"), selection: $securityId) {
          Text(L10n.text("Please select")).tag("")
          ForEach(visibility.securities(in: document, retaining: [securityId])) {
            Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
          }
        }
        if let security = selectedSecurity {
          Text(L10n.text("Security currency: %@", security.currency))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
    BookingField(isPortfolio ? L10n.text("Portfolio") : L10n.text("Account")) {
      Picker(isPortfolio ? L10n.text("Portfolio") : L10n.text("Account"), selection: $ownerId) {
        Text(L10n.text("Please select")).tag("")
        if isPortfolio {
          ForEach(AssetVisibility.active.portfolios(in: document, retaining: [row?.ownerId ?? ""])) {
            Text(assetStatusLabel(labels.portfolio($0.id), retired: $0.retired)).tag($0.id)
          }
        } else {
          ForEach(
            document.accounts.filter {
              ($0.retired != true || $0.id == row?.ownerId)
                && (copyDraft == nil || $0.currency == copyDraft?.source.currency)
            }
          ) {
            Text(assetStatusLabel(labels.account($0.id), retired: $0.retired)).tag($0.id)
          }
        }
      }.disabled(row != nil && !canEditOwnerAssignment)
    }
    if isTrade && (row == nil || canEditReferenceAccountAssignment) {
      BookingField(L10n.text("Reference Account")) {
        Picker(L10n.text("Reference Account"), selection: $peer) {
          Text(L10n.text("Please select")).tag("")
          ForEach(referenceAccountChoices) {
            Text(assetStatusLabel(labels.account($0.id), retired: $0.retired)).tag($0.id)
          }
        }
      }
    } else if isTrade, let linkedTrade
    {
      BookingField(L10n.text("Reference Account")) {
        Text(assetStatusLabel(labels.account(linkedTrade.ownerId),
          retired: document.accounts.first { $0.id == linkedTrade.ownerId }?.retired))
      }
    }
    HStack(alignment: .top, spacing: 16) {
      BookingField(L10n.text("Date")) {
        DatePicker(L10n.text("Date"), selection: $date, displayedComponents: .date)
      }
      BookingField(L10n.text("Time · Optional")) {
        TextField("HH:MM:SS", text: $time).accessibilityLabel(L10n.text("Time"))
          .help(L10n.text("Enter hours and minutes, with optional seconds."))
          .frame(maxWidth: 160)
      }
    }
    if row == nil && type == "TRANSFER_OUT" {
      targetFields(labels)
    } else if let linkedTransfer {
      BookingField(L10n.text("Counter Account")) { Text(labels.account(linkedTransfer.ownerId)) }
      if linkedTransfer.currency != row?.currency {
        BookingField(L10n.text("Counter Amount in %@", linkedTransfer.currency)) {
          TextField(L10n.text("Counter Amount"), text: $targetAmount).accessibilityLabel(
            L10n.text("Counter Amount"))
        }
      }
    }
    if !isPortfolio && type == "DIVIDENDS" {
      DividendExDateFields(draft: $exDate, bookingDate: date, security: selectedSecurity)
    }
    if isPortfolio || type == "DIVIDENDS" {
      HStack(alignment: .top, spacing: 16) {
        BookingField(
          L10n.text("Shares"),
          validation: isPortfolio && !shares.isEmpty && !positiveInput(shares)
            ? L10n.text("Enter a positive number of shares.") : nil
        ) {
          TextField(L10n.text("Shares"), text: $shares)
            .accessibilityLabel(L10n.text("Shares")).focused($entryFocus, equals: .shares)
        }
        if isTrade && editableUnits {
          BookingField(
            L10n.text("Price · %@", selectedSecurity?.currency ?? currency),
            validation: usesQuote && !trade.quote.isEmpty && !positiveInput(trade.quote)
              ? L10n.text("Enter a positive price.") : nil
          ) {
            TextField(L10n.text("Price"), text: $trade.quote).accessibilityLabel(L10n.text("Price"))
              .onChange(of: trade.quote) { _, _ in trade.calculatesFromQuote = true }
            if let price = BookingTradeDraft.suggestedPrice(
              selectedSecurity, date: WorkbenchFormat.iso(date))
            {
              Button(L10n.text("Use price from %@", WorkbenchFormat.dayLabel(price.date))) {
                trade.quote = WorkbenchFormat.number(price.value)
                trade.calculatesFromQuote = true
              }.font(.caption).buttonStyle(.link)
            }
          }
        }
      }
    }
  }

  @ViewBuilder private var settlementFields: some View {
    if isTrade && editableUnits {
      Toggle(L10n.text("Calculate from price"), isOn: $trade.calculatesFromQuote)
        .toggleStyle(.switch).controlSize(.small)
      if usesQuote {
        HStack {
          Text(L10n.text("Gross value"))
          Spacer()
          FinancialValue(
            calculation.map {
              WorkbenchFormat.money($0.gross, selectedSecurity?.currency ?? currency)
            } ?? "—")
        }
        if let pair = foreignPair {
          BookingField(L10n.text("Exchange Rate (%@ per %@)", pair.quote, pair.base)) {
            TextField(L10n.text("Exchange rate"), text: $foreignGross.rate).accessibilityLabel(
              L10n.text("Exchange rate"))
          }
          HStack {
            Text(L10n.text("Converted gross value"))
            Spacer()
            FinancialValue(
              calculation.map { WorkbenchFormat.money($0.convertedGross, currency) } ?? "—")
          }
        }
      }
    }
    if showUnits {
      if editableUnits {
        BookingField(L10n.text("Fees · %@", currency)) {
          TextField(L10n.text("Fees"), text: $fee, prompt: Text("0,00")).accessibilityLabel(
            L10n.text("Fees"))
        }
        BookingField(L10n.text("Taxes · %@", currency)) {
          TextField(L10n.text("Taxes"), text: $tax, prompt: Text("0,00")).accessibilityLabel(
            L10n.text("Taxes"))
        }
      } else {
        Text(L10n.text("The imported fees and taxes will be preserved."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    if !usesQuote {
      BookingField(
        isTrade
          ? (type == "BUY" ? L10n.text("Total debit") : L10n.text("Total credit"))
          : L10n.text("Amount")
      ) {
        TextField(L10n.text("Amount"), text: $amount)
          .accessibilityLabel(L10n.text("Amount")).focused($entryFocus, equals: .amount)
        if isTrade { Text(settlementDetail).font(.caption).foregroundStyle(.secondary) }
      }
    }
    if usesQuote {
      Divider()
      VStack(alignment: .leading, spacing: 8) {
        Text(type == "BUY" ? L10n.text("Total debit") : L10n.text("Total credit")).font(.headline)
        FinancialValue(WorkbenchFormat.money(calculation?.total, currency))
          .font(.system(size: 28, weight: .semibold)).monospacedDigit()
        Text(settlementDetail).font(.caption).foregroundStyle(.secondary)
      }
      .padding(14).frame(maxWidth: .infinity, alignment: .leading)
      .background(WorkbenchStyle.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
    }
    BookingField(L10n.text("Currency")) {
      if isTrade || linkedTransfer != nil || copyDraft != nil {
        Text(currency)
      } else {
        TextField(L10n.text("Currency"), text: $currency).accessibilityLabel(L10n.text("Currency"))
      }
    }
    if !usesQuote, let pair = foreignPair { foreignFields(pair) }
  }

  private var settlementDetail: String {
    type == "BUY"
      ? L10n.text("Debit including fees and taxes") : L10n.text("Credit after fees and taxes")
  }

  private func updateOwnerDefaults(_ id: String) {
    if isPortfolio {
      let referenceId = activePortfolios.first(where: { $0.id == id })?.referenceAccountId
      peer = activeAccounts.first(where: { $0.id == referenceId })?.id ?? ""
    } else {
      peer = ""
    }
    let accountId = isPortfolio ? peer : id
    currency =
      document.accounts.first(where: { $0.id == accountId })?.currency
      ?? document.baseCurrency
    target = ""
  }

  private func targetFields(_ labels: BookingImportLabels) -> some View {
    Group {
      Picker(
        isPortfolio ? L10n.text("Destination Portfolio") : L10n.text("Destination Account"),
        selection: $target
      ) {
        Text(L10n.text("Please select")).tag("")
        if isPortfolio {
          ForEach(activePortfolios.filter { $0.id != ownerId }) { value in
            Text(assetStatusLabel(labels.portfolio(value.id), retired: value.retired)).tag(value.id)
          }
        } else {
          ForEach(activeAccounts.filter { $0.id != ownerId }) { value in
            Text(labels.account(value.id)).tag(value.id)
          }
        }
      }.onChange(of: target) { _, _ in targetAmount = "" }
      if !isPortfolio, let targetCurrency,
        targetCurrency != WorkbenchFormat.trimmed(currency).uppercased()
      {
        TextField(L10n.text("Destination Amount in %@", targetCurrency), text: $targetAmount)
      }
    }
  }

  @ViewBuilder private func foreignFields(_ pair: CurrencyPair) -> some View {
    Section(L10n.text("Foreign Currency Statement")) {
      if (row?.units.filter { $0.type == "GROSS_VALUE" }.count ?? 0) > 1 {
        Text(L10n.text("The imported currency conversion details will be preserved."))
          .font(.caption).foregroundStyle(.secondary)
      } else {
        BookingField(L10n.text("Gross Amount in %@", pair.base)) {
          TextField(L10n.text("Gross Amount in %@", pair.base), text: $foreignGross.amount)
        }
        BookingField(L10n.text("Exchange Rate (%@ per %@)", pair.quote, pair.base)) {
          TextField(L10n.text("Exchange rate"), text: $foreignGross.rate).accessibilityLabel(
            L10n.text("Exchange rate"))
        }
        Text(
          type == "BUY"
            ? L10n.text("The transaction amount is the debit including fees and taxes.")
            : L10n.text("The transaction amount is the credit after fees and taxes.")
        ).font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private func prepareBooking() throws -> PreparedBooking {
    if let copyDraft {
      let transaction = try copyDraft.transaction(
        ownerId: ownerId, type: type, date: date, time: time, amount: amount, note: note,
        in: document, stamp: DocumentStamp(model))
      return PreparedBooking(transaction: transaction)
    }
    return try BookingSettlementDraft(
      ownerType: ownerType, ownerId: ownerId, type: type, date: date, time: time,
      amount: amount, currency: currency, shares: shares, securityId: securityId,
      note: note, peer: peer, target: target, targetAmount: targetAmount, fee: fee,
      tax: tax, foreignGross: foreignGross, exDate: exDate, trade: trade
    ).prepare(in: document, original: row)
  }

  private func save(andNew: Bool = false) {
    guard !hidesFinancialValues, !saving else { return }
    do {
      let prepared = try prepareBooking()
      let peerAccount = optional(peer)
      let targetOwner = optional(target)
      saving = true
      Task {
        defer { saving = false }
        await finishSave(prepared.transaction, peerAccountId: peerAccount, targetOwnerId: targetOwner,
          targetAmount: prepared.targetAmount, andNew: andNew)
      }
    } catch { self.error = error.localizedDescription }
  }

  private func finishSave(
    _ transaction: PortfolioCore.Transaction, peerAccountId: String? = nil,
    targetOwnerId: String? = nil, targetAmount: String? = nil, andNew: Bool = false
  ) async {
    if effectiveSession.isCurrent(in: model), await model.saveTransactionInBackground(
      transaction, peerAccountId: peerAccountId, targetOwnerId: targetOwnerId, targetAmount: targetAmount)
    {
      if andNew {
        continuationSession = EditorSession(document: DocumentStamp(model))
        amount = ""
        shares = ""
        fee = ""
        tax = ""
        note = ""
        foreignGross.amount = ""
        self.targetAmount = ""
        error = nil
      } else {
        dismiss()
      }
    } else {
      error = model.error
      model.error = nil
    }
  }

  private func remove() {
    guard !saving, let id = row?.id else { return }
    saving = true
    Task {
      defer { saving = false }
      if effectiveSession.isCurrent(in: model), await model.deleteTransactionInBackground(id) {
        dismiss()
      } else {
        error = model.error
        model.error = nil
      }
    }
  }
}

/// Optional prefilled values for a new draft; never changes the existing transaction path.
package struct BookingEditorDraft {
  package let date, time, shares, quote, fees, taxes: String
  package init(
    date: String, time: String, shares: String, quote: String, fees: String, taxes: String
  ) {
    self.date = date
    self.time = time
    self.shares = shares
    self.quote = quote
    self.fees = fees
    self.taxes = taxes
  }
}
