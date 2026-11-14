import UIKit
import XCTest

extension CockpitPhoneUITests {
  @MainActor
  func testJournalExportsSelectionAndDeletesSelectedRows() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    let more = app.buttons["phone.tab.more"]
    XCTAssertFalse(app.buttons["Transactions"].exists)
    tap(more, in: app)
    XCTAssertTrue(app.buttons["phone.section.transactions"].exists)
    tap(app.buttons["phone.section.transactions"], in: app)
    XCTAssertTrue(more.isSelected)
    tap(app.buttons["Back"], in: app)
    XCTAssertTrue(app.buttons["phone.section.transactions"].exists)
    tap(app.buttons["phone.section.transactions"], in: app)
    let month = app.staticTexts["June 2025"]
    XCTAssertTrue(month.waitForExistence(timeout: 10))
    let filters = app.buttons["phone.journal.filters"]
    tap(filters, in: app)
    tap(app.buttons["phone.journal.sort"], in: app)
    tap(app.buttons["Amount"], in: app)
    XCTAssertTrue(month.waitForNonExistence(timeout: 10))
    tap(app.buttons["Reset filters"], in: app)
    tap(filters, in: app)
    XCTAssertTrue(month.waitForExistence(timeout: 10))

    let actions = app.buttons["phone.journal.actions"]
    XCTAssertFalse(actions.exists)

    tap(app.buttons["phone.journal.select"], in: app)
    let dividend = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Dividend", "12,34")).firstMatch
    let fee = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Fees", "1,23")).firstMatch
    tap(dividend, in: app)
    tap(fee, in: app)
    tap(actions, in: app)
    XCTAssertFalse(app.buttons["Current view as CSV …"].exists)
    tap(app.buttons["Selection as CSV …"], in: app)
    _ = saveExportInLocalFiles(app, prefix: "Cockpit-Journal-Test")
    let saved = app.descendants(matching: .any).matching(identifier: "phone.csv.saved")
      .matching(NSPredicate(format: "label CONTAINS %@", "Cockpit-Selected-Transactions")).firstMatch
    XCTAssertTrue(saved.waitForExistence(timeout: 10), app.debugDescription)
    tap(actions, in: app)
    tap(app.buttons["phone.journal.delete-selection"], in: app)
    tap(app.sheets.buttons["Delete"], in: app)
    XCTAssertTrue(dividend.waitForNonExistence(timeout: 10))
    XCTAssertFalse(fee.exists)
  }

  @MainActor
  func testSecuritiesDirectoryAndDetailOfferHoldingsAndContextualBooking() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    assertExampleSecurity(app)
    let holding = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Synthetisches Depot")).firstMatch
    XCTAssertTrue(holding.waitForExistence(timeout: 15), app.debugDescription)
    let chart = app.descendants(matching: .any)["chart.price-history.plot"].firstMatch
    XCTAssertTrue(chart.waitForExistence(timeout: 10))
    let ordered = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
      chart.exists && holding.exists && chart.frame.minY < holding.frame.minY
    }, object: nil)
    XCTAssertEqual(XCTWaiter.wait(for: [ordered], timeout: 10), .completed,
      "The price chart must appear above the holdings after layout settles.")
    tap(holding, in: app)
    XCTAssertTrue(app.staticTexts["Cost Basis"].firstMatch.waitForExistence(timeout: 15))
    XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Holdings as of")).firstMatch.exists)
    tap(holding, in: app)
    let history = app.scrollViews.firstMatch.buttons["Transactions"].firstMatch
    tap(history, in: app)
    let dividend = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
      "Dividend", "12,34")).firstMatch
    XCTAssertTrue(dividend.waitForExistence(timeout: 10))
    tap(history, in: app)
    let record = app.buttons["phone.security.record"]
    let plan = app.buttons["phone.security.add-plan"]
    let actionsOrdered = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
      history.exists && record.exists && plan.exists
        && history.frame.minY < record.frame.minY && record.frame.minY < plan.frame.minY
    }, object: nil)
    XCTAssertEqual(XCTWaiter.wait(for: [actionsOrdered], timeout: 10), .completed,
      "The booking and plan actions must follow transactions after layout settles.")
    tap(record, in: app)
    tap(app.buttons["Sell"], in: app)
    XCTAssertTrue(app.buttons["phone.booking.owner"].label.contains("Synthetisches Depot"))
    XCTAssertTrue(app.buttons["phone.booking.type"].label.contains("Sell"))
    XCTAssertTrue(app.buttons["phone.booking.security"].label.contains("Synthetische Beispielaktie"))
    tap(app.buttons["phone.task.cancel"], in: app)
    tap(plan, in: app)
    XCTAssertTrue(app.staticTexts["phone.page.title"].waitForExistence(timeout: 10))
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Add investment plan")
    let plannedSecurity = app.buttons["phone.plan.security"].firstMatch
    XCTAssertTrue(plannedSecurity.waitForExistence(timeout: 10))
    let selectedSecurity = plannedSecurity.label + " " + (plannedSecurity.value as? String ?? "")
    XCTAssertTrue(selectedSecurity.contains("Synthetische Beispielaktie")
      || app.staticTexts["Synthetische Beispielaktie"].firstMatch.exists, selectedSecurity)
    tap(app.buttons["phone.tab.securities"], in: app)
    tap(app.buttons["phone.securities.select"], in: app)
    let security = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Synthetische Beispielaktie")).firstMatch
    tap(security, in: app)
    let clear = app.buttons["phone.securities.clear-selection"]
    tap(clear, in: app)
    XCTAssertFalse(clear.exists)
    XCTAssertTrue(app.buttons["phone.securities.select"].exists)
    tap(security, in: app)
    tap(app.buttons["phone.securities.actions"], in: app)
    tap(app.buttons["Set inactive …"], in: app)
    tap(app.sheets.buttons["Set inactive"], in: app)
    XCTAssertTrue(security.waitForNonExistence(timeout: 10))
  }

  @MainActor
  func testDuplicateCashBookingAndReverseDelivery() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    addDeposit("17.25", in: app)
    let deposits = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "17,25"))
    tap(deposits.firstMatch, in: app)
    XCTAssertTrue(app.staticTexts["Booking data"].exists)
    let amount = app.staticTexts["phone.booking.amount"]
    XCTAssertTrue(amount.label.contains("17,25"))
    tap(app.buttons["phone.privacy"], in: app)
    XCTAssertTrue(amount.wait(for: \.label, toEqual: "Value hidden", timeout: 5))
    XCTAssertFalse(app.buttons["Edit Transaction"].isEnabled)
    tap(app.buttons["phone.privacy"], in: app)
    tap(app.buttons["Edit Transaction"], in: app)
    XCTAssertTrue(app.textFields["Amount"].exists)
    tap(app.buttons["Cancel"], in: app)
    tap(app.buttons["phone.booking.duplicate"], in: app)
    tap(app.buttons["Cancel"], in: app)
    app.buttons["Back"].tap()
    XCTAssertEqual(deposits.count, 1)
    tap(deposits.firstMatch, in: app)
    tap(app.buttons["phone.booking.duplicate"], in: app)
    tap(app.buttons["phone.booking.save"], in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Transaction details")
    app.buttons["Back"].tap()
    XCTAssertEqual(deposits.count, 2)

    let inbound = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Inbound Delivery")).firstMatch
    tap(inbound, in: app)
    tap(app.buttons["phone.booking.reverse"], in: app)
    let review = app.staticTexts["Inbound Delivery → Outbound Delivery"]
    XCTAssertTrue(review.waitForExistence(timeout: 10))
    tap(app.buttons["phone.booking.apply-reversal"], in: app)
    XCTAssertTrue(app.staticTexts["Outbound Delivery"].waitForExistence(timeout: 10))
    app.buttons["Back"].tap()
    XCTAssertFalse(inbound.exists)
    XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Outbound Delivery")).firstMatch.exists)
  }

  @MainActor
  func testForeignCurrencyTransferOpensBothLegsAndUndoRestoresThem() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    openAccounts(app)
    tap(app.buttons["Add account"], in: app)
    let name = app.textFields["Name"]
    tap(name, in: app)
    name.typeText("Transfer test reserve\n")
    let currency = app.textFields["Currency"]
    tap(currency, in: app)
    currency.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "CHF\n")
    tap(app.buttons["Save"], in: app)

    openJournal(app)
    tap(app.buttons["phone.booking.new"], in: app)
    tap(app.buttons["phone.booking.owner"], in: app)
    tap(app.buttons["Synthetisches Konto"], in: app)
    tap(app.buttons["phone.booking.type"], in: app)
    tap(app.buttons["Transfer Out"], in: app)
    tap(app.buttons["phone.booking.destination"], in: app)
    tap(app.buttons["Transfer test reserve"], in: app)
    let amount = app.textFields["Amount"]
    tap(amount, in: app)
    amount.typeText("63.19")
    let target = app.textFields["Target amount (CHF)"]
    tap(target, in: app)
    target.typeText("60")
    saveBookingAndWait(in: app)
    let outgoing = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
      "Transfer Out", "63,19")).firstMatch
    tap(outgoing, in: app)

    let peer = app.buttons["phone.booking.counterpart"]
    XCTAssertTrue(peer.waitForExistence(timeout: 10))
    XCTAssertTrue(peer.label.contains("Transfer test reserve"))
    XCTAssertTrue(peer.label.contains("60,00"), peer.label)
    tap(peer, in: app)
    XCTAssertTrue(app.staticTexts["Transfer In"].waitForExistence(timeout: 10))
    tap(app.buttons["Delete transaction"], in: app)
    tap(app.sheets.buttons["Delete transaction"], in: app)
    openJournal(app)
    XCTAssertFalse(outgoing.exists)

    app.buttons["More"].tap()
    tap(app.buttons["phone.section.settings"], in: app)
    tap(app.buttons["History"], in: app)
    tap(app.buttons["Undo Last Change"], in: app)
    openJournal(app)
    tap(outgoing, in: app)
    tap(peer, in: app)
    XCTAssertTrue(app.staticTexts["Transfer In"].waitForExistence(timeout: 10))
  }

  @MainActor
  func testSecuritiesTransferLinksPortfoliosAndProtectsTheDestination() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    openAccounts(app)
    let portfolioName = "Transfer test depot"
    let portfolio = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", portfolioName)).firstMatch
    func createPortfolio() {
      tap(app.buttons["Add securities account"], in: app)
      let name = app.textFields["Name"]
      tap(name, in: app)
      name.typeText(portfolioName + "\n")
      tap(app.buttons["Save"], in: app)
    }
    createPortfolio()
    tap(portfolio, in: app)
    tap(app.buttons["Edit"], in: app)
    tap(app.buttons["phone.entity.delete"], in: app)
    tap(app.sheets.buttons["Delete"], in: app)
    XCTAssertFalse(portfolio.exists)
    createPortfolio()

    openJournal(app)
    tap(app.buttons["phone.booking.new"], in: app)
    tap(app.buttons["phone.booking.owner"], in: app)
    tap(app.buttons["Synthetisches Depot"], in: app)
    tap(app.buttons["phone.booking.type"], in: app)
    tap(app.buttons["Transfer Out"], in: app)
    tap(app.buttons["phone.booking.security"], in: app)
    tap(app.buttons["Synthetische Beispielaktie"], in: app)
    // Select from the system menu before the numeric keyboard can resize the form.
    let destination = app.buttons["phone.booking.destination"]
    tap(destination, in: app)
    let option = app.buttons[portfolioName]
    XCTAssertTrue(option.waitForExistence(timeout: 10))
    option.tap()
    XCTAssertTrue(destination.wait(for: \.label, toEqual: "Destination, " + portfolioName, timeout: 10))
    let amount = app.textFields["Amount"]
    tap(amount, in: app)
    amount.typeText("89.50")
    let shares = app.textFields["Shares"]
    tap(shares, in: app)
    shares.typeText("2.5")
    tap(app.buttons["phone.booking.save"], in: app)
    let transfer = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
      "Transfer Out", "89,50")).firstMatch
    tap(transfer, in: app)
    let partner = app.buttons["phone.booking.counterpart"]
    XCTAssertTrue(partner.waitForExistence(timeout: 10))
    XCTAssertTrue(partner.label.contains(portfolioName), partner.label)
    tap(partner, in: app)
    XCTAssertTrue(app.staticTexts["Transfer In"].waitForExistence(timeout: 10))

    openAccounts(app)
    tap(portfolio, in: app)
    tap(app.buttons["Edit"], in: app)
    tap(app.buttons["phone.entity.delete"], in: app)
    tap(app.sheets.buttons["Delete"], in: app)
    XCTAssertTrue(app.staticTexts["Transactions or investment plans use this portfolio."].waitForExistence(timeout: 10))
  }

  @MainActor
  func testTradeFiltersAndLinkedBookingsAfterClosingPosition() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    tap(app.buttons["phone.tab.more"], in: app)
    tap(app.buttons["phone.section.trades"], in: app)
    let sort = app.buttons["phone.trade.sort"]
    tap(sort, in: app)
    tap(app.buttons["Start date"], in: app)
    tap(app.buttons["Open"], in: app)
    tap(app.buttons["phone.trade.open"].firstMatch, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Trade details")
    let buy = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Buy")).firstMatch
    tap(buy, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Transaction details")
    app.buttons["Back"].tap()
    app.buttons["Back"].tap()
    XCTAssertTrue(app.buttons["Open"].isSelected)

    openJournal(app)
    tap(app.buttons["phone.booking.new"], in: app)
    tap(app.buttons["phone.booking.owner"], in: app)
    tap(app.buttons["Synthetisches Depot"], in: app)
    tap(app.buttons["phone.booking.type"], in: app)
    tap(app.buttons["Sell"], in: app)
    tap(app.buttons["phone.booking.security"], in: app)
    tap(app.buttons["Synthetische Beispielaktie"], in: app)
    let price = app.textFields["Price"]
    tap(price, in: app)
    price.typeText("200")
    dismissEditorKeyboard(in: app)
    let shares = app.textFields["Shares"]
    tap(shares, in: app)
    shares.typeText("8.5")
    saveBookingAndWait(in: app)

    tap(app.buttons["phone.tab.more"], in: app)
    tap(app.buttons["phone.section.trades"], in: app)
    tap(app.buttons["Closed"], in: app)
    let closed = app.buttons["phone.trade.closed"].firstMatch
    tap(closed, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Trade details")
    let sell = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Sell")).firstMatch
    tap(sell, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Transaction details")
  }

  @MainActor
  func testNewDepositAppearsInTheJournal() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    addDeposit("17.25", in: app)

    let deposit = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "17,25")).firstMatch
    XCTAssertTrue(deposit.waitForExistence(timeout: 10))
    deposit.tap()
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Transaction details")
  }

  @MainActor
  func testLedgerReportsAndJournalKeepTheirOwnScope() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    tap(app.buttons["phone.tab.performance"], in: app)
    tap(app.buttons["phone.analysis.settings"], in: app)
    let scope = app.buttons["phone.report.scope"].firstMatch
    tap(scope, in: app)
    app.buttons["Synthetisches Konto"].tap()
    XCTAssertTrue(scope.label.contains("Synthetisches Konto"))
    tap(app.buttons["Overview"], in: app)
    XCTAssertTrue(app.staticTexts["Capital Gain"].waitForExistence(timeout: 15))
    XCTAssertTrue(app.buttons["phone.holding.11111111-1111-4111-8111-111111111111"].waitForExistence(timeout: 15))

    openAccounts(app)
    let portfolio = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Synthetisches Depot")).firstMatch
    tap(portfolio, in: app)
    let value = app.descendants(matching: .any).matching(identifier: "phone.ledger.portfolio-value").firstMatch
    XCTAssertTrue(value.waitForExistence(timeout: 10))
    XCTAssertTrue(value.label.contains("1.063,56"), value.label)
    let position = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Synthetische Beispielaktie")).firstMatch
    tap(position, in: app)
    XCTAssertTrue(app.staticTexts["Cost Basis"].firstMatch.waitForExistence(timeout: 10))
    let reference = app.buttons["phone.ledger.reference-account"]
    tap(reference, in: app)
    let balance = app.descendants(matching: .any).matching(identifier: "phone.ledger.balance").firstMatch
    XCTAssertTrue(balance.waitForExistence(timeout: 10))
    XCTAssertTrue(balance.label.contains("306,12"), balance.label)
    XCTAssertTrue(app.staticTexts["Balance History"].firstMatch.waitForExistence(timeout: 10))
    XCTAssertTrue(app.buttons["phone.ledger.period"].exists)

    tap(app.buttons["phone.ledger.open-transactions"], in: app)
    let accountScope = app.buttons["phone.journal.scope"].firstMatch
    XCTAssertTrue(accountScope.waitForExistence(timeout: 10))
    XCTAssertTrue(accountScope.label.contains("Synthetisches Konto"), accountScope.label)
    tap(app.buttons["phone.booking.new"], in: app)
    let bookingOwner = app.buttons["phone.booking.owner"].firstMatch
    XCTAssertTrue(bookingOwner.waitForExistence(timeout: 10))
    XCTAssertTrue(bookingOwner.label.contains("Synthetisches Konto"), bookingOwner.label)
  }

  @MainActor
  func testWeightedAccountGroupIsAvailableToReportsAndJournal() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.groups"], in: app)
    tap(app.buttons["Add Account Group"], in: app)
    let name = app.textFields["Name"]
    tap(name, in: app)
    name.typeText("Weighted savings\n")
    tap(app.switches["Synthetisches Konto"], in: app)
    tap(app.switches["Synthetisches Depot"], in: app)
    let weight = app.textFields["Weight for Synthetisches Konto in percent"]
    app.scrollViews.firstMatch.swipeDown()
    tap(weight, in: app)
    weight.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue,
      count: (weight.value as? String ?? "").count) + "50")
    dismissEditorKeyboard(in: app)
    tap(app.buttons["Save"], in: app)

    let group = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Weighted savings")).firstMatch
    tap(group, in: app)
    let weighted = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
      "Synthetisches Konto", "50")).firstMatch
    XCTAssertTrue(weighted.waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["Group Performance"].waitForExistence(timeout: 15), app.debugDescription)
    XCTAssertTrue(app.staticTexts["Group Holdings"].exists)
    let holding = app.buttons["phone.group.holding"].firstMatch
    XCTAssertTrue(holding.label.contains("8,5"), holding.label)
    app.buttons["phone.privacy"].tap()
    XCTAssertFalse(holding.label.contains("8,5"), holding.label)
    app.buttons["phone.privacy"].tap()
    tap(app.buttons["Open transactions"], in: app)
    let scope = app.buttons["phone.journal.scope"].firstMatch
    XCTAssertTrue(scope.waitForExistence(timeout: 10))
    XCTAssertTrue(scope.label.contains("Weighted savings"), scope.label)
    app.buttons["Back"].tap()
    tap(app.buttons["Use as report scope"], in: app)
    XCTAssertTrue(app.staticTexts["Weighted savings"].firstMatch.waitForExistence(timeout: 10))

    app.buttons["More"].tap()
    tap(app.buttons["phone.section.groups"], in: app)
    tap(group, in: app)
    tap(app.buttons["Edit"], in: app)
    tap(app.buttons["phone.entity.delete"], in: app)
    app.sheets.buttons["Delete"].tap()
    XCTAssertTrue(app.buttons["Add Account Group"].waitForExistence(timeout: 10),
      app.staticTexts["phone.page.title"].label)
    XCTAssertFalse(group.exists)
  }

  @MainActor
  func testJournalDateRangeAppliesOnlyOnConfirmation() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    openJournal(app)
    tap(app.buttons["phone.journal.scope"], in: app)
    tap(app.buttons["Synthetisches Konto"], in: app)
    tap(app.buttons["phone.journal.filters"], in: app)
    let period = app.buttons["phone.journal.period"]
    XCTAssertEqual(period.value as? String, "Entire period")
    tap(period, in: app)
    tap(app.buttons["Custom period"], in: app)
    XCTAssertTrue(app.datePickers["chart.period.from"].firstMatch.waitForExistence(timeout: 10))
    tap(app.buttons["Cancel"], in: app)
    XCTAssertEqual(period.value as? String, "Entire period")
    tap(period, in: app)
    tap(app.buttons["Custom period"], in: app)
    tap(app.buttons["chart.period.apply"], in: app)
    XCTAssertNotEqual(period.value as? String, "Entire period")
    tap(period, in: app)
    tap(app.buttons["Clear date filter"], in: app)
    XCTAssertEqual(period.value as? String, "Entire period")
    XCTAssertTrue(app.buttons["phone.journal.scope"].label.contains("Synthetisches Konto"))
  }
}
