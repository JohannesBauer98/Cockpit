import Foundation

public enum LedgerError: Error, LocalizedError {
  case invalid(String)
  public var errorDescription: String? {
    if case .invalid(let message) = self { return message }
    return nil
  }
}

public enum LedgerCommands {
  private static let accountTypes: Set<String> = [
    "DEPOSIT", "REMOVAL", "BUY", "SELL", "TRANSFER_IN", "TRANSFER_OUT", "DIVIDENDS", "INTEREST",
    "INTEREST_CHARGE", "FEES", "FEES_REFUND", "TAXES", "TAX_REFUND",
  ]
  private static let portfolioTypes: Set<String> = [
    "BUY", "SELL", "DELIVERY_INBOUND", "DELIVERY_OUTBOUND", "TRANSFER_IN", "TRANSFER_OUT",
  ]

  public static func validate(_ document: PortfolioDocument) throws {
    let accountIds = Set(document.accounts.map(\.id))
    let portfolioIds = Set(document.portfolios.map(\.id))
    let securityIds = Set(document.securities.map(\.id))
    guard accountIds.count == document.accounts.count,
      portfolioIds.count == document.portfolios.count,
      securityIds.count == document.securities.count,
      Set(document.transactions.map(\.id)).count == document.transactions.count
    else { throw LedgerError.invalid("Einträge besitzen doppelte IDs.") }
    for portfolio in document.portfolios {
      if let id = portfolio.referenceAccountId, !accountIds.contains(id) {
        throw LedgerError.invalid("Das Verrechnungskonto eines Depots fehlt.")
      }
    }
    if let groups = document.portfolioGroups {
      guard Set(groups.map(\.id)).count == groups.count,
        groups.allSatisfy({
          !$0.id.isEmpty && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        })
      else {
        throw LedgerError.invalid("Kontengruppen benötigen eindeutige IDs und einen Namen.")
      }
      for group in groups {
        let accounts = Set(group.accountIds)
        let portfolios = Set(group.portfolioIds)
        guard !accounts.isEmpty || !portfolios.isEmpty,
          accounts.count == group.accountIds.count, portfolios.count == group.portfolioIds.count,
          accounts.isSubset(of: accountIds), portfolios.isSubset(of: portfolioIds)
        else {
          throw LedgerError.invalid(
            "Die Kontengruppe enthält fehlende oder doppelte Konten/Depots oder ist leer.")
        }
        if !group.hasValidWeights {
          throw LedgerError.invalid(
            "Ein Gruppengewicht ist ungültig oder gehört nicht zu einem Mitglied.")
        }
      }
    }
    for security in document.securities {
      if let details = security.latestDetails {
        guard security.latest != nil else {
          throw LedgerError.invalid("Aktuelle Kursdetails benötigen einen aktuellen Kurs.")
        }
        if let high = details.high { try number(high, scale: 8, label: "Tageshoch") }
        if let low = details.low { try number(low, scale: 8, label: "Tagestief") }
        if let volume = details.volume {
          guard volume.range(of: "^-?[0-9]+$", options: .regularExpression) != nil,
            let integer = Int64(volume), integer != -1
          else {
            throw LedgerError.invalid("Das Handelsvolumen ist keine gültige ganze Zahl.")
          }
        }
      }
    }
    for t in document.transactions {
      guard
        t.ownerType == "account"
          ? accountIds.contains(t.ownerId)
          : t.ownerType == "portfolio" && portfolioIds.contains(t.ownerId)
      else { throw LedgerError.invalid("Buchung ohne gültiges Konto oder Depot.") }
      guard (t.ownerType == "account" ? accountTypes : portfolioTypes).contains(t.type) else {
        throw LedgerError.invalid("Buchungstyp \(t.type) wird noch nicht unterstützt.")
      }
      try number(t.amount, scale: 2, label: "Betrag")
      try number(t.shares, scale: 8, label: "Stückzahl")
      if let id = t.securityId, !securityIds.contains(id) {
        throw LedgerError.invalid("Wertpapier einer Buchung fehlt.")
      }
      if t.ownerType == "portfolio" && t.securityId == nil {
        throw LedgerError.invalid("Depotbuchungen benötigen ein Wertpapier.")
      }
      if t.ownerType == "account",
        document.accounts.first(where: { $0.id == t.ownerId })?.currency != t.currency
      {
        throw LedgerError.invalid("Die Buchungswährung stimmt nicht mit dem Konto überein.")
      }
      guard validDateTime(t.date) else {
        throw LedgerError.invalid("Eine Buchung enthält ein ungültiges Datum.")
      }
      if let exDate = t.exDate {
        guard t.ownerType == "account", exDate.contains("T"), validDateTime(exDate) else {
          throw LedgerError.invalid("Das Ex-Datum benötigt eine Kontobuchung und einen gültigen Zeitpunkt.")
        }
      }
      for unit in t.units {
        guard ["FEE", "TAX", "GROSS_VALUE"].contains(unit.type), unit.currency == t.currency else {
          throw LedgerError.invalid("Gebühren-, Steuer- oder Umrechnungseinheit ist ungültig.")
        }
        try number(unit.amount, scale: 2, label: "Gebühr/Steuer")
        if let value = unit.forexAmount {
          try number(value, scale: 2, label: "Fremdwährungsbetrag")
        }
        let hasForex =
          unit.forexAmount != nil || unit.forexCurrency != nil || unit.exchangeRate != nil
        if hasForex || unit.type == "GROSS_VALUE" {
          guard unit.forexAmount != nil, let currency = unit.forexCurrency,
            currency.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil,
            let rateText = unit.exchangeRate,
            rateText.range(of: "^[0-9]+(\\.[0-9]+)?$", options: .regularExpression) != nil,
            let rate = Decimal(string: rateText, locale: Locale(identifier: "en_US_POSIX")),
            rate > 0
          else {
            throw LedgerError.invalid(
              "Eine Fremdwährungseinheit benötigt Betrag, Währung und positiven Wechselkurs.")
          }
        }
      }
    }
    let groups = Dictionary(
      grouping: document.transactions.filter { $0.crossEntryId != nil }, by: { $0.crossEntryId! })
    for pair in groups.values {
      guard pair.count == 2 else {
        throw LedgerError.invalid("Eine Gegenbuchung fehlt oder ist mehrfach vorhanden.")
      }
      let a = pair[0]
      let b = pair[1]
      let trade =
        ["BUY", "SELL"].contains(a.type) && a.type == b.type && a.ownerType != b.ownerType
        && a.securityId == b.securityId && a.currency == b.currency
        && amount(a.amount) == amount(b.amount)
      let transfer =
        Set([a.type, b.type]) == Set(["TRANSFER_IN", "TRANSFER_OUT"]) && a.ownerType == b.ownerType
        && a.ownerId != b.ownerId
        && (a.ownerType == "account"
          || a.securityId == b.securityId && amount(a.shares) == amount(b.shares)
            && a.currency == b.currency)
      guard trade || transfer else {
        throw LedgerError.invalid("Verknüpfte Buchungen passen nicht zusammen.")
      }
    }
    let txIds = Set(document.transactions.map(\.id))
    for plan in document.plans {
      guard plan.transactionIds.allSatisfy(txIds.contains) else {
        throw LedgerError.invalid("Eine erzeugte Sparplanbuchung fehlt.")
      }
      if let months = plan.manuallyBookedMonths {
        guard Set(months.keys).isSubset(of: plan.transactionIds),
          Set(months.values).count == months.count,
          months.values.allSatisfy({ validDay($0 + "-01") })
        else { throw LedgerError.invalid("An investment plan has invalid booked months.") }
      }
    }
  }
  public static func upsert(
    _ input: Transaction, in document: inout PortfolioDocument, peerAccountId: String? = nil,
    targetOwnerId: String? = nil, targetAmount: String? = nil
  ) throws {
    var updated = document
    try apply(
      input, in: &updated, peerAccountId: peerAccountId, targetOwnerId: targetOwnerId,
      targetAmount: targetAmount)
    document = updated
  }
  private static func apply(
    _ input: Transaction, in document: inout PortfolioDocument, peerAccountId: String?,
    targetOwnerId: String?, targetAmount: String?
  ) throws {
    var t = input
    if let index = document.transactions.firstIndex(where: { $0.id == t.id }) {
      let old = document.transactions[index]
      let ownerChanged = old.ownerId != t.ownerId || old.ownerType != t.ownerType
      guard old.ownerType == t.ownerType && old.type == t.type,
        !ownerChanged || canChangeAssignment(from: old, to: t, in: document)
      else {
        throw LedgerError.invalid("Buchungsart und Konto lassen sich nachträglich nicht ändern.")
      }
      t.crossEntryId = old.crossEntryId
      t.sourcePath = old.sourcePath
      if let group = old.crossEntryId,
        let peerIndex = document.transactions.firstIndex(where: {
          $0.crossEntryId == group && $0.id != old.id
        })
      {
        var peer = document.transactions[peerIndex]
        if t.ownerType == "portfolio", ["BUY", "SELL"].contains(t.type),
          let peerAccountId
        {
          guard let account = document.accounts.first(where: { $0.id == peerAccountId }),
            account.currency == t.currency
          else {
            throw LedgerError.invalid(
              "Ein Verrechnungskonto in der Buchungswährung ist erforderlich.")
          }
          peer.ownerId = account.id
        }
        if t.date != old.date { peer.date = t.date }
        if t.note != old.note { peer.note = t.note }
        if t.securityId != old.securityId { peer.securityId = t.securityId }
        if peer.currency == t.currency && t.amount != old.amount {
          peer.amount = t.amount
        } else if peer.currency != t.currency, let targetAmount {
          try number(targetAmount, scale: 2, label: "Zielbetrag")
          peer.amount = targetAmount
        }
        // Newly created trade cash legs have no shares or units. Preserve any
        // pre-existing source values when editing imported trades, as PP does.
        if !["BUY", "SELL"].contains(t.type) && t.shares != old.shares {
          peer.shares = t.shares
        }
        if t.ownerType == "account" && ["TRANSFER_IN", "TRANSFER_OUT"].contains(t.type)
          && (t.amount != old.amount || t.currency != old.currency
            || peer.amount != document.transactions[peerIndex].amount)
        {
          try reconcileTransferUnits(&t, &peer)
        }
        try validateConversionEdit(from: document.transactions[peerIndex], to: peer)
        document.transactions[peerIndex] = peer
      }
      try validateConversionEdit(from: old, to: t)
      document.transactions[index] = t
    } else {
      t.sourcePath = nil
      t.crossEntryId = nil
      if t.ownerType == "portfolio" && ["BUY", "SELL"].contains(t.type) {
        let accountId =
          peerAccountId
          ?? document.portfolios.first(where: { $0.id == t.ownerId })?.referenceAccountId
        guard let account = document.accounts.first(where: { $0.id == accountId }),
          account.currency == t.currency
        else {
          throw LedgerError.invalid(
            "Ein Verrechnungskonto in der Buchungswährung ist erforderlich.")
        }
        t.crossEntryId = UUID().uuidString
        var peer = t
        peer.id = UUID().uuidString
        peer.ownerType = "account"
        peer.ownerId = account.id
        peer.shares = "0"
        peer.units = []
        document.transactions.append(peer)
      } else if t.type == "TRANSFER_OUT" {
        guard let targetOwnerId, targetOwnerId != t.ownerId else {
          throw LedgerError.invalid("Ein anderes Zielkonto oder Zieldepot ist erforderlich.")
        }
        var peer = t
        peer.id = UUID().uuidString
        peer.ownerId = targetOwnerId
        peer.type = "TRANSFER_IN"
        if t.ownerType == "account" {
          guard let account = document.accounts.first(where: { $0.id == targetOwnerId }) else {
            throw LedgerError.invalid("Zielkonto fehlt.")
          }
          peer.currency = account.currency
          peer.units = []
          if account.currency != t.currency {
            guard let targetAmount else {
              throw LedgerError.invalid("Bitte einen Fremdwährungs-Zielbetrag eingeben.")
            }
            try number(targetAmount, scale: 2, label: "Zielbetrag")
            guard amount(targetAmount) > 0 else {
              throw LedgerError.invalid("Zielbetrag muss größer als null sein.")
            }
            peer.amount = targetAmount
          }
        } else if !document.portfolios.contains(where: { $0.id == targetOwnerId }) {
          throw LedgerError.invalid("Zieldepot fehlt.")
        }
        t.crossEntryId = UUID().uuidString
        peer.crossEntryId = t.crossEntryId
        if t.ownerType == "account" { try reconcileTransferUnits(&t, &peer) }
        document.transactions.append(peer)
      } else if t.type == "TRANSFER_IN"
        || t.ownerType == "account" && ["BUY", "SELL"].contains(t.type)
      {
        throw LedgerError.invalid(
          "Diese Buchung benötigt einen Gegenposten. Bitte den Kauf im Depot oder den Übertrag am Ausgangskonto erfassen."
        )
      }
      document.transactions.append(t)
    }
    try validate(document)
  }
  public static func deleteTransaction(_ id: String, in document: inout PortfolioDocument) {
    guard let old = document.transactions.first(where: { $0.id == id }) else { return }
    document.transactions.removeAll {
      $0.id == id || old.crossEntryId != nil && $0.crossEntryId == old.crossEntryId
    }
    prunePlanLinks(in: &document)
  }
  /// Validate the complete selection before removing any rows. Counterparts and plan links
  /// are removed together, including when both sides of one transaction are selected.
  @discardableResult public static func deleteTransactions(
    _ selectedIds: Set<String>, in document: inout PortfolioDocument
  ) throws -> Int {
    guard !selectedIds.isEmpty else { throw LedgerError.invalid("Keine Buchungen ausgewählt.") }
    let existing = Set(document.transactions.map(\.id))
    guard selectedIds.isSubset(of: existing) else {
      throw LedgerError.invalid(
        "Die Buchungsauswahl ist nicht mehr aktuell. Bitte erneut auswählen.")
    }
    let count = document.transactions.count
    let pairs = Set(
      document.transactions.filter { selectedIds.contains($0.id) }.compactMap(\.crossEntryId))
    document.transactions.removeAll {
      selectedIds.contains($0.id) || $0.crossEntryId.map(pairs.contains) == true
    }
    prunePlanLinks(in: &document)
    return count - document.transactions.count
  }

  private static func prunePlanLinks(in document: inout PortfolioDocument) {
    let remaining = Set(document.transactions.map(\.id))
    for index in document.plans.indices {
      document.plans[index].transactionIds.removeAll { !remaining.contains($0) }
      if let months = document.plans[index].manuallyBookedMonths {
        let retained = months.filter { remaining.contains($0.key) }
        document.plans[index].manuallyBookedMonths = retained.isEmpty ? nil : retained
      }
    }
  }
  private static func canChangeAssignment(
    from old: Transaction, to updated: Transaction, in document: PortfolioDocument
  ) -> Bool {
    guard old.ownerType == "portfolio", updated.ownerType == "portfolio",
      document.portfolios.contains(where: { $0.id == updated.ownerId })
    else { return false }
    if ["BUY", "SELL"].contains(old.type), let group = old.crossEntryId {
      return document.transactions.contains {
        $0.crossEntryId == group && $0.id != old.id && $0.ownerType == "account"
          && $0.type == old.type
      }
    }
    return old.crossEntryId == nil && ["DELIVERY_INBOUND", "DELIVERY_OUTBOUND"].contains(old.type)
  }
  private static func validateConversionEdit(from old: Transaction, to updated: Transaction) throws
  {
    // Transfers have their own explicit source/target-amount reconciliation.
    guard !["TRANSFER_IN", "TRANSFER_OUT"].contains(old.type) else { return }
    let previous = old.units.filter { $0.type == "GROSS_VALUE" }
    guard !previous.isEmpty else { return }
    func charges(_ transaction: Transaction) -> Decimal {
      transaction.units.filter { $0.type == "FEE" || $0.type == "TAX" }
        .reduce(Decimal(0)) { $0 + amount($1.amount) }
    }
    let subtractCharges: Bool
    if updated.ownerType == "portfolio" {
      subtractCharges = ["BUY", "DELIVERY_INBOUND"].contains(updated.type)
    } else {
      subtractCharges = ["REMOVAL", "BUY", "FEES", "TAXES", "INTEREST_CHARGE"].contains(
        updated.type)
    }
    let gross = amount(updated.amount) + (subtractCharges ? -charges(updated) : charges(updated))
    let previousGross = amount(old.amount) + (subtractCharges ? -charges(old) : charges(old))
    guard
      previousGross != gross || old.currency != updated.currency
        || old.securityId != updated.securityId
    else { return }
    let current = updated.units.filter { $0.type == "GROSS_VALUE" }
    guard current.count == 1, current != previous else {
      throw LedgerError.invalid(
        "Bei dieser Änderung muss auch der Fremdwährungs-Bruttobetrag neu angegeben werden. Bitte die Wertpapierbuchung mit ihren Umrechnungsdaten bearbeiten."
      )
    }
    guard gross >= 0, amount(current[0].amount) == gross else {
      throw LedgerError.invalid(
        "Fremdwährungs-Bruttobetrag, Nettobetrag und Gebühren/Steuern passen nicht zusammen.")
    }
  }
  private static func reconcileTransferUnits(_ a: inout Transaction, _ b: inout Transaction) throws
  {
    if a.currency == b.currency {
      return
    }
    let source = a.type == "TRANSFER_OUT" ? a : b
    let target = a.type == "TRANSFER_OUT" ? b : a
    guard amount(source.amount) > 0 && amount(target.amount) > 0 else {
      throw LedgerError.invalid("Fremdwährungsüberträge benötigen positive Beträge.")
    }
    var scaled = amount(source.amount) / amount(target.amount) * 10_000_000_000
    var truncated = Decimal()
    NSDecimalRound(&truncated, &scaled, 0, .down)
    if scaled - truncated > Decimal(string: "0.5")! { truncated += 1 }
    let unit = TransactionUnit(
      type: "GROSS_VALUE", amount: source.amount, currency: source.currency,
      forexAmount: target.amount, forexCurrency: target.currency,
      exchangeRate: NSDecimalNumber(decimal: truncated / 10_000_000_000).stringValue)
    func replaceGross(
      _ transaction: inout Transaction, with replacement: TransactionUnit, required: Bool
    ) throws {
      let indices = transaction.units.indices.filter { transaction.units[$0].type == "GROSS_VALUE" }
      guard indices.count <= 1 else {
        throw LedgerError.invalid("Der Übertrag enthält mehrere Umrechnungseinheiten.")
      }
      if let index = indices.first {
        guard transaction.units[index].forexCurrency == replacement.forexCurrency else {
          throw LedgerError.invalid(
            "Die bestehende Umrechnungseinheit gehört zu einer anderen Währung.")
        }
        transaction.units[index] = replacement
      } else if required {
        transaction.units.append(replacement)
      }
    }
    let reverse = TransactionUnit(
      type: "GROSS_VALUE", amount: target.amount, currency: target.currency,
      forexAmount: source.amount, forexCurrency: source.currency,
      exchangeRate: NSDecimalNumber(decimal: amount(target.amount) / amount(source.amount))
        .stringValue)
    if a.type == "TRANSFER_OUT" {
      try replaceGross(&a, with: unit, required: true)
      try replaceGross(&b, with: reverse, required: false)
    } else {
      try replaceGross(&b, with: unit, required: true)
      try replaceGross(&a, with: reverse, required: false)
    }
  }
  private static func amount(_ text: String) -> Decimal {
    Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) ?? 0
  }
  private static func number(_ text: String, scale: Int, label: String) throws {
    guard text.range(of: "^[0-9]{1,20}(\\.[0-9]{1,\(scale)})?$", options: .regularExpression) != nil
    else { throw LedgerError.invalid("\(label) ist ungültig oder hat zu viele Nachkommastellen.") }
    var factor = Decimal(1)
    for _ in 0..<scale { factor *= 10 }
    guard amount(text) * factor <= Decimal(Int64.max) else {
      throw LedgerError.invalid(
        "\(label) überschreitet den von Portfolio Performance unterstützten Wertebereich.")
    }
  }
  private static func validDateTime(_ text: String) -> Bool {
    guard
      text.range(
        of: "^\\d{4}-\\d{2}-\\d{2}(T([01]\\d|2[0-3]):[0-5]\\d(:[0-5]\\d(\\.\\d{1,9})?)?)?$",
        options: .regularExpression) != nil
    else { return false }
    return validDay(String(text.prefix(10)))
  }
  private static func validDay(_ text: String) -> Bool {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.dateFormat = "yyyy-MM-dd"
    formatter.isLenient = false
    guard let value = formatter.date(from: text) else { return false }
    return formatter.string(from: value) == text
  }
}
