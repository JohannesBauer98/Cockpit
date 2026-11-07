import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

package struct TransactionEditor: View {
  package let row: PortfolioCore.Transaction?
  private let copyDraft: BookingCopyDraft?
  private let linkedTransfer: PortfolioCore.Transaction?
  @ObservedObject package var model: FeatureModel
  package let session: EditorSession
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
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

  package init(
    row: PortfolioCore.Transaction?, context: BookingContext?, session: EditorSession,
    model: FeatureModel,
    copyDraft: BookingCopyDraft? = nil
  ) {
    self.row = row
    self.model = model
    self.session = session
    self.copyDraft = copyDraft
    let linkedTransfer: PortfolioCore.Transaction? =
      if let row, row.ownerType == "account", let group = row.crossEntryId,
        ["TRANSFER_IN", "TRANSFER_OUT"].contains(row.type)
      {
        model.document.transactions.first {
          $0.crossEntryId == group && $0.id != row.id && $0.ownerType == "account"
        }
      } else { nil }
    self.linkedTransfer = linkedTransfer
    let defaults = BookingDefaults(model.document, context: context)
    let seed = row ?? copyDraft?.source
    _ownerType = State(initialValue: seed?.ownerType ?? defaults.ownerType)
    _ownerId = State(initialValue: seed?.ownerId ?? defaults.ownerId)
    _type = State(initialValue: seed?.type ?? defaults.type)
    _date = State(initialValue: WorkbenchFormat.day(seed?.date) ?? Date())
    _exDate = State(initialValue: DividendExDateDraft(row?.exDate))
    _time = State(initialValue: WorkbenchFormat.transactionTime(seed?.date))
    _amount = State(initialValue: seed?.amount ?? "")
    _currency = State(initialValue: seed?.currency ?? defaults.currency)
    _shares = State(initialValue: row?.shares ?? "")
    _securityId = State(initialValue: row?.securityId ?? defaults.securityId)
    _note = State(initialValue: seed?.note ?? "")
    _peer = State(initialValue: defaults.peerAccountId)
    _targetAmount = State(initialValue: linkedTransfer?.amount ?? "")
    _fee = State(initialValue: row?.units.first(where: { $0.type == "FEE" })?.amount ?? "")
    _tax = State(initialValue: row?.units.first(where: { $0.type == "TAX" })?.amount ?? "")
    let originalSecurity = model.document.securities.first { $0.id == row?.securityId }
    let originalPair = row.flatMap {
      ForeignGrossDraft.pair(
        type: $0.type, securityCurrency: originalSecurity?.currency, bookingCurrency: $0.currency)
    }
    _foreignGross = State(initialValue: ForeignGrossDraft(original: row, pair: originalPair))
  }

  private var document: PortfolioDocument { model.document }
  private var isPortfolio: Bool { ownerType == "portfolio" }
  private var isTrade: Bool { isPortfolio && ["BUY", "SELL"].contains(type) }
  private var includesSecurity: Bool {
    isPortfolio || type == "DIVIDENDS" || row?.securityId != nil
  }
  private var showUnits: Bool {
    isTrade || type == "DIVIDENDS"
      || row?.units.contains(where: { $0.type == "FEE" || $0.type == "TAX" }) == true
  }
  private var editableUnits: Bool {
    let units = row?.units.filter { $0.type == "FEE" || $0.type == "TAX" } ?? []
    return Set(units.map(\.type)).count == units.count
      && units.allSatisfy {
        $0.forexCurrency == nil && $0.forexAmount == nil && $0.exchangeRate == nil
          && $0.currency == row?.currency
      }
  }
  private var foreignPair: CurrencyPair? {
    ForeignGrossDraft.pair(
      type: type, securityCurrency: document.securities.first { $0.id == securityId }?.currency,
      bookingCurrency: currency)
  }
  private var targetCurrency: String? {
    linkedTransfer?.currency ?? document.accounts.first { $0.id == target }?.currency
  }

  package var body: some View {
    let labels = BookingImportLabels(document)
    SheetLayout(
      title: copyDraft != nil
        ? L10n.text("Duplicate Transaction")
        : row == nil ? L10n.text("Record Transaction") : L10n.text("Edit transaction"),
      subtitle: copyDraft != nil
        ? L10n.text("Edit the details of the new account transaction.")
        : row?.crossEntryId == nil ? nil : L10n.text("Linked to a Counter Transaction"),
      error: error,
      actionTitle: copyDraft == nil ? L10n.text("Save") : L10n.text("Save as New Transaction"),
      cancel: { dismiss() }, submit: save
    ) {
      Picker(L10n.text("Scope"), selection: $ownerType) {
        Text(L10n.text("Account")).tag("account")
        Text(L10n.text("Portfolio")).tag("portfolio")
      }.disabled(row != nil || copyDraft != nil)
      Picker(isPortfolio ? L10n.text("Portfolio") : L10n.text("Account"), selection: $ownerId) {
        Text(L10n.text("Please select")).tag("")
        if isPortfolio {
          ForEach(visibility.portfolios(in: document, retaining: [ownerId])) { value in
            Text(assetStatusLabel(labels.portfolio(value.id), retired: value.retired)).tag(value.id)
          }
        } else {
          let accounts =
            copyDraft.map { draft in
              document.accounts.filter { $0.currency == draft.source.currency }
            } ?? document.accounts
          ForEach(accounts) { value in
            Text(labels.account(value.id)).tag(value.id)
          }
        }
      }.disabled(row != nil)
      Picker(L10n.text("Transaction type"), selection: $type) {
        let choices =
          copyDraft != nil
          ? BookingCopyDraft.types
          : isPortfolio ? portfolioBookingTypes : accountBookingTypes
        if !choices.contains(type) { Text(bookingLabel(type)).tag(type) }
        ForEach(choices, id: \.self) { Text(bookingLabel($0)).tag($0) }
      }.disabled(row != nil)
      DatePicker(L10n.text("Date"), selection: $date, displayedComponents: .date)
      TextField(L10n.text("Time"), text: $time, prompt: Text("HH:MM:SS · optional"))
        .help(L10n.text("Enter hours and minutes, with optional seconds."))
      if row == nil && isTrade {
        Picker(L10n.text("Reference Account"), selection: $peer) {
          Text(L10n.text("Please select")).tag("")
          ForEach(document.accounts) { value in
            Text(labels.account(value.id)).tag(value.id)
          }
        }
      }
      if row == nil && type == "TRANSFER_OUT" {
        targetFields(labels)
      } else if let linkedTransfer {
        let accountName = document.accounts.first { $0.id == linkedTransfer.ownerId }?.name ?? "—"
        LabeledContent(
          L10n.text("Counter Account"), value: "\(accountName) · \(linkedTransfer.currency)")
        if linkedTransfer.currency != row?.currency {
          TextField(L10n.text("Counter Amount in %@", linkedTransfer.currency), text: $targetAmount)
        }
      }
      if includesSecurity {
        Picker(L10n.text("Security"), selection: $securityId) {
          Text(L10n.text("Please select")).tag("")
          ForEach(visibility.securities(in: document, retaining: [securityId])) { value in
            Text(assetStatusLabel(value.name, retired: value.retired)).tag(value.id)
          }
        }
      }
      if !isPortfolio && type == "DIVIDENDS" {
        DividendExDateFields(
          draft: $exDate, bookingDate: date,
          security: document.securities.first { $0.id == securityId })
      }
      TextField(L10n.text("Amount"), text: $amount)
      if linkedTransfer != nil || copyDraft != nil {
        LabeledContent(L10n.text("Currency"), value: currency)
      } else {
        TextField(L10n.text("Currency"), text: $currency)
      }
      if isPortfolio || type == "DIVIDENDS" { TextField(L10n.text("Shares"), text: $shares) }
      if showUnits {
        if editableUnits {
          TextField(L10n.text("Fees"), text: $fee)
          TextField(L10n.text("Taxes"), text: $tax)
        } else {
          Text(L10n.text("The imported fees and taxes will be preserved.")).font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      if let foreignPair { foreignFields(foreignPair) }
      TextField(L10n.text("Note"), text: $note, axis: .vertical).lineLimit(2...4)
      if row != nil {
        Button(L10n.text("Delete Transaction …"), role: .destructive) { deleting = true }
      }
    }
    .onChange(of: ownerType) { _, value in
      type = value == "portfolio" ? "BUY" : "DEPOSIT"
      let selected =
        (value == "portfolio"
          ? document.portfolios.first { $0.retired != true }?.id : document.accounts.first?.id)
        ?? ""
      if ownerId == selected { updateOwnerDefaults(selected) }
      ownerId = selected
    }
    .onChange(of: ownerId) { _, value in
      updateOwnerDefaults(value)
    }
    .onChange(of: peer) { _, value in
      if let account = document.accounts.first(where: { $0.id == value }) {
        currency = account.currency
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

  private func updateOwnerDefaults(_ id: String) {
    if isPortfolio {
      peer = document.portfolios.first(where: { $0.id == id })?.referenceAccountId ?? ""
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
          let portfolios = visibility.portfolios(in: document, retaining: [target])
          ForEach(portfolios.filter { $0.id != ownerId }) { value in
            Text(assetStatusLabel(labels.portfolio(value.id), retired: value.retired)).tag(value.id)
          }
        } else {
          ForEach(document.accounts.filter { $0.id != ownerId }) { value in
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
        TextField(L10n.text("Gross Amount in %@", pair.base), text: $foreignGross.amount)
        TextField(
          L10n.text("Exchange Rate (%@ per %@)", pair.quote, pair.base), text: $foreignGross.rate)
        Text(
          type == "BUY"
            ? L10n.text("The transaction amount is the debit including fees and taxes.")
            : L10n.text("The transaction amount is the credit after fees and taxes.")
        ).font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private func save() {
    do {
      if let copyDraft {
        let transaction = try copyDraft.transaction(
          ownerId: ownerId, type: type, date: date, time: time, amount: amount, note: note,
          in: document, stamp: DocumentStamp(model))
        finishSave(transaction)
        return
      }
      guard !ownerId.isEmpty else {
        throw ViewInputError(L10n.text("Select an account or portfolio."))
      }
      if isPortfolio || type == "DIVIDENDS" {
        guard !securityId.isEmpty else { throw ViewInputError(L10n.text("Select a security.")) }
      }
      if row == nil && isTrade && peer.isEmpty {
        throw ViewInputError(L10n.text("Select a reference account."))
      }
      if row == nil && type == "TRANSFER_OUT" && target.isEmpty {
        throw ViewInputError(L10n.text("Select a destination for the transfer."))
      }
      let currency = try WorkbenchFormat.validatedCurrency(currency)
      let enteredAmount = try WorkbenchFormat.localizedDecimal(amount, label: L10n.text("Amount"))
      let amount =
        if let row, WorkbenchFormat.decimal(row.amount) == WorkbenchFormat.decimal(enteredAmount) {
          row.amount
        } else { enteredAmount }
      let shares = try WorkbenchFormat.localizedDecimal(
        shares.isEmpty ? "0" : shares, label: L10n.text("Shares"))
      if isPortfolio && (WorkbenchFormat.decimal(shares) ?? 0) <= 0 {
        throw ViewInputError(L10n.text("The number of shares must be greater than zero."))
      }
      var units = row?.units ?? []
      if showUnits && editableUnits {
        units = try editedTransactionCharges(units, fee: fee, tax: tax, currency: currency)
      }
      let counterpartAmount: String?
      if let targetCurrency, targetCurrency != currency,
        linkedTransfer != nil || (row == nil && type == "TRANSFER_OUT" && !isPortfolio)
      {
        let label =
          linkedTransfer == nil ? L10n.text("Destination Amount") : L10n.text("Counter Amount")
        let amount = try WorkbenchFormat.localizedDecimal(targetAmount, label: label)
        if let linkedTransfer,
          WorkbenchFormat.decimal(linkedTransfer.amount) == WorkbenchFormat.decimal(amount)
        {
          counterpartAmount = linkedTransfer.amount
        } else {
          counterpartAmount = amount
        }
      } else {
        counterpartAmount = nil
      }
      let date = try WorkbenchFormat.transactionDate(date, time: time, preserving: row?.date)
      var transaction = PortfolioCore.Transaction(
        id: row?.id ?? UUID().uuidString, ownerType: ownerType, ownerId: ownerId, type: type,
        date: date, amount: amount, currency: currency, shares: shares,
        securityId: includesSecurity ? optional(securityId) : nil, note: optional(note),
        crossEntryId: row?.crossEntryId,
        units: units, sourcePath: row?.sourcePath,
        exDate: !isPortfolio && type == "DIVIDENDS" ? exDate.value : row?.exDate)
      try foreignGross.apply(to: &transaction, original: row, pair: foreignPair)
      finishSave(
        transaction, peerAccountId: optional(peer), targetOwnerId: optional(target),
        targetAmount: counterpartAmount)
    } catch { self.error = error.localizedDescription }
  }

  private func finishSave(
    _ transaction: PortfolioCore.Transaction, peerAccountId: String? = nil,
    targetOwnerId: String? = nil, targetAmount: String? = nil
  ) {
    if session.commit(
      in: model,
      {
        model.saveTransaction(
          transaction, peerAccountId: peerAccountId, targetOwnerId: targetOwnerId,
          targetAmount: targetAmount)
      })
    {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }

  private func remove() {
    guard let id = row?.id else { return }
    if session.commit(in: model, { model.deleteTransaction(id) }) {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}
