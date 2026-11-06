import Foundation
import PortfolioCore

struct DocumentStamp: Equatable, Sendable {
  let identity: UUID
  let revision: Int64
}

extension DocumentStamp {
  @MainActor init(_ model: AppModel) {
    self.init(identity: model.documentIdentity, revision: model.documentRevision)
  }
}

struct EditorSession {
  let document: DocumentStamp

  @MainActor func commit(in model: AppModel, _ action: () -> Bool) -> Bool {
    guard model.databaseReady, document == DocumentStamp(model) else {
      model.error =
        L10n.text("Das Portfolio wurde seit dem Öffnen geändert. Schließe diesen Entwurf und öffne die Bearbeitung erneut.")
      return false
    }
    return action()
  }
}

enum FirstBookingAction: Equatable {
  case addAccount
  case recordDeposit

  init?(_ document: PortfolioDocument) {
    guard document.transactions.isEmpty else { return nil }
    self = document.accounts.contains { $0.retired != true } ? .recordDeposit : .addAccount
  }
}

struct SecurityPlanLaunch: Identifiable {
  let id = UUID()
  let securityId: String
  let project: UUID

  func security(in document: PortfolioDocument, project: UUID) -> Security? {
    guard self.project == project else { return nil }
    return document.securities.first { $0.id == securityId }
  }
}

func applyInvestmentPlanDraft(
  _ plan: InvestmentPlan, launch: SecurityPlanLaunch?, project: UUID,
  to document: inout PortfolioDocument
) throws {
  if let launch {
    guard launch.security(in: document, project: project) != nil else {
      throw ViewInputError(
        L10n.text("Das Portfolio oder Wertpapier wurde gewechselt. Öffne den Sparplan erneut."))
    }
    guard plan.transactionIds.isEmpty, !document.plans.contains(where: { $0.id == plan.id }) else {
      throw ViewInputError(L10n.text("Aus diesem Entwurf kann nur ein neuer Sparplan angelegt werden."))
    }
  }
  if plan.type == "PURCHASE_OR_DELIVERY" {
    guard document.securities.contains(where: { $0.id == plan.securityId }),
      let portfolio = document.portfolios.first(where: { $0.id == plan.portfolioId })
    else { throw ViewInputError(L10n.text("Wähle ein vorhandenes Wertpapier und Depot aus.")) }
    if plan.accountId == nil,
      !document.accounts.contains(where: { $0.id == portfolio.referenceAccountId })
    {
      throw ViewInputError(L10n.text("Das Depot benötigt ein Verrechnungskonto zur Bestimmung der Währung."))
    }
  } else if plan.accountId == nil {
    throw ViewInputError(L10n.text("Wähle ein Konto aus."))
  }
  if let account = plan.accountId, !document.accounts.contains(where: { $0.id == account }) {
    throw ViewInputError(L10n.text("Das gewählte Konto ist nicht mehr vorhanden."))
  }
  upsert(plan, in: &document.plans)
}

struct BookingCopyDraft: Identifiable {
  static let types = [
    "DEPOSIT", "REMOVAL", "INTEREST", "INTEREST_CHARGE", "FEES", "FEES_REFUND", "TAXES",
    "TAX_REFUND",
  ]

  let id = UUID()
  let source: Transaction
  let stamp: DocumentStamp

  init?(sourceId: String, document: PortfolioDocument, stamp: DocumentStamp) {
    guard let source = document.transactions.first(where: { $0.id == sourceId }),
      Self.supports(source, in: document)
    else { return nil }
    self.source = source
    self.stamp = stamp
  }

  static func supports(_ row: Transaction, in document: PortfolioDocument) -> Bool {
    row.ownerType == "account" && types.contains(row.type)
      && row.crossEntryId == nil && row.units.isEmpty && row.securityId == nil && row.exDate == nil
      && WorkbenchFormat.decimal(row.shares) == 0
      && document.accounts.contains { $0.id == row.ownerId && $0.currency == row.currency }
      && !document.plans.contains { $0.transactionIds.contains(row.id) }
  }

  func transaction(
    ownerId: String, type: String, date: Date, time: String, amount: String, note: String,
    in document: PortfolioDocument, stamp: DocumentStamp
  ) throws -> Transaction {
    guard self.stamp == stamp, document.transactions.contains(source),
      Self.supports(source, in: document)
    else { throw ViewInputError(L10n.text("Die Buchung wurde geändert. Öffne einen neuen Entwurf.")) }
    guard Self.types.contains(type),
      let account = document.accounts.first(where: {
        $0.id == ownerId && $0.currency == source.currency
      })
    else {
      throw ViewInputError(
        L10n.text("Wähle ein Konto in der ursprünglichen Währung und eine einfache Buchungsart."))
    }
    let enteredAmount = try WorkbenchFormat.localizedDecimal(amount, label: L10n.text("Betrag"))
    let unchanged = WorkbenchFormat.decimal(enteredAmount) == WorkbenchFormat.decimal(source.amount)
    let timestamp = try WorkbenchFormat.transactionDate(date, time: time, preserving: source.date)
    let trimmed = WorkbenchFormat.trimmed(note)
    let note = note == (source.note ?? "") ? source.note : trimmed.isEmpty ? nil : trimmed
    return Transaction(
      id: UUID().uuidString, ownerType: "account", ownerId: ownerId, type: type, date: timestamp,
      amount: unchanged ? source.amount : enteredAmount, currency: account.currency,
      shares: source.shares, note: note)
  }
}

func upsert<T: Identifiable>(_ item: T, in list: inout [T]) {
  if let index = list.firstIndex(where: { $0.id == item.id }) {
    list[index] = item
  } else {
    list.append(item)
  }
}
