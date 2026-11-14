import UIKit
import XCTest

extension CockpitPhoneUITests {
  @MainActor
  func testWatchlistMembershipAndSecurityNavigation() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.watchlists"], in: app)
    tap(app.buttons["phone.watchlist.new"], in: app)
    let name = app.textFields["Name"]
    tap(name, in: app)
    name.typeText("Research list\n")
    let search = app.textFields["Search for a security"]
    tap(search, in: app)
    search.typeText("Beispielaktie\n")
    tap(app.switches["Synthetische Beispielaktie"], in: app)
    tap(app.buttons["Save"], in: app)
    let list = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Research list")).firstMatch
    tap(app.buttons["phone.watchlist.all"], in: app)
    let member = app.buttons["phone.watchlist.member.11111111-1111-4111-8111-111111111111"]
    tap(member, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Synthetische Beispielaktie")
    app.buttons["Back"].tap()
    app.buttons["Back"].tap()
    tap(list, in: app)
    tap(app.buttons["Edit"], in: app)
    tap(name, in: app)
    name.typeText(" updated\n")
    tap(app.switches["Synthetische Beispielaktie"], in: app)
    tap(app.buttons["Save"], in: app)
    XCTAssertTrue(app.staticTexts["No securities assigned yet."].waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["Research list updated"].exists)
    tap(app.buttons["Edit"], in: app)
    tap(app.buttons["phone.entity.delete"], in: app)
    app.sheets.buttons["Delete"].tap()
    XCTAssertTrue(app.staticTexts["No watchlists"].waitForExistence(timeout: 10))
    assertExampleSecurity(app)
  }

  @MainActor
  func testAutomaticPurchasePlanRunsOnceWhenReopeningPortfolio() {
    continueAfterFailure = false
    let app = launch(importFixtures: ["COCKPIT_TEST_PLANNING_DATE": "2025-06-30"])
    importExample(app)
    assertExampleSecurity(app)
    tap(app.buttons["Add investment plan"], in: app)
    let name = app.textFields["Name"]
    tap(name, in: app)
    name.typeText("Automatic purchase\n")
    tap(app.buttons["phone.plan.portfolio"], in: app)
    tap(app.buttons["Synthetisches Depot"], in: app)
    tap(app.buttons["phone.plan.account"], in: app)
    tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Synthetisches Konto")).firstMatch, in: app)
    let amount = app.textFields["Amount in account currency"]
    tap(amount, in: app)
    amount.typeText("50")
    tap(app.switches["phone.plan.automatic"], in: app)
    tap(app.buttons["Save"], in: app)

    let plan = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Automatic purchase")).firstMatch
    func reopenPlan() {
      reopenPortfolio(app)
      tap(app.buttons["More"], in: app)
      tap(app.buttons["phone.section.plans"], in: app)
      tap(plan, in: app)
    }
    reopenPlan()
    let bookings = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
      "Buy", "50,00"))
    XCTAssertTrue(bookings.firstMatch.waitForExistence(timeout: 15), app.debugDescription)
    let count = bookings.count
    reopenPlan()
    XCTAssertTrue(bookings.firstMatch.waitForExistence(timeout: 10))
    XCTAssertEqual(bookings.count, count)
    tap(bookings.firstMatch, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Transaction details")
    XCTAssertTrue(app.buttons["phone.booking.counterpart"].exists)
  }

  @MainActor
  func testWatchlistQuoteUpdateAndRefreshAfterReopening() {
    continueAfterFailure = false
    let app = launch(marketData: true)
    importExample(app)
    addSyntheticProviderSecurity(app)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.watchlists"], in: app)
    tap(app.buttons["phone.watchlist.new"], in: app)
    let name = app.textFields["Name"]
    tap(name, in: app)
    name.typeText("Watch quote test\n")
    tap(app.switches["Synthetic listing"], in: app)
    tap(app.switches["Synthetische Beispielaktie"], in: app)
    tap(app.buttons["Save"], in: app)
    tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Watch quote test")).firstMatch, in: app)
    tap(app.buttons["phone.quotes.update"], in: app)
    tap(app.buttons["Historical quotes"], in: app)
    let listing = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Synthetic listing")).firstMatch
    tap(listing, in: app)
    tap(app.buttons["phone.security.quotes"], in: app)
    let historical = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "123,45")).firstMatch
    let latest = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "101,9")).firstMatch
    XCTAssertTrue(historical.waitForExistence(timeout: 15))
    XCTAssertFalse(latest.exists)
    tap(historical, in: app)
    let field = app.textFields["Quote in EUR"]
    tap(field, in: app)
    let previousValue = field.value as? String ?? ""
    XCTAssertFalse(previousValue.isEmpty)
    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previousValue.count) + "151.25")
    tap(app.buttons["Save"], in: app)
    let kept = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "151,25")).firstMatch
    XCTAssertTrue(kept.waitForExistence(timeout: 10), app.debugDescription)

    app.buttons["Overview"].tap()
    openPortfolioSwitcher(app)
    tap(app.buttons["New portfolio"], in: app)
    let newPortfolio = app.textFields["Portfolio name"]
    tap(newPortfolio, in: app)
    newPortfolio.typeText("Quote refresh switch")
    tap(app.buttons["Create portfolio"], in: app)
    openPortfolioSwitcher(app)
    let original = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@",
      "phone.portfolio.recent", "synthetic")).firstMatch
    tap(original, in: app)
    app.buttons["Securities"].tap()
    tap(listing, in: app)
    tap(app.buttons["phone.security.quotes"], in: app)
    XCTAssertTrue(latest.waitForExistence(timeout: 15), app.debugDescription)
    XCTAssertTrue(kept.exists)
    XCTAssertFalse(historical.exists)
  }

  @MainActor
  func testAutomaticDeliveryWithdrawalAndInterestPlans() {
    continueAfterFailure = false
    let app = launch(importFixtures: ["COCKPIT_TEST_PLANNING_DATE": "2025-06-30"])
    importExample(app)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.plans"], in: app)
    func enter(_ name: String, amount: String) {
      let field = app.textFields["Name"]
      tap(field, in: app)
      field.typeText(name + "\n")
      setSwitch(app.switches["phone.plan.automatic"], to: true, in: app)
      let input = app.textFields["Amount in account currency"]
      tap(input, in: app)
      input.typeText(amount)
      tap(app.buttons["Save"], in: app)
    }
    func createCashPlan(_ name: String, type: String, amount: String) {
      tap(app.buttons["Add Investment Plan"], in: app)
      tap(app.buttons["phone.plan.type"], in: app)
      tap(app.buttons[type], in: app)
      tap(app.buttons["phone.plan.account"], in: app)
      tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Synthetisches Konto")).firstMatch, in: app)
      enter(name, amount: amount)
      XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Investment Plans")
    }
    createCashPlan("Regular interest", type: "Interest", amount: "14.62")
    createCashPlan("Regular withdrawal", type: "Withdrawal", amount: "17.27")

    assertExampleSecurity(app)
    tap(app.buttons["Add investment plan"], in: app)
    tap(app.buttons["phone.plan.portfolio"], in: app)
    tap(app.buttons["Synthetisches Depot"], in: app)
    enter("Regular delivery", amount: "27.81")
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Synthetische Beispielaktie")
    reopenPortfolio(app)
    openJournal(app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Transactions")

    func booking(_ type: String, amount: String) -> XCUIElement {
      app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", type, amount)).firstMatch
    }
    XCTAssertTrue(booking("Interest", amount: "14,62").waitForExistence(timeout: 15), app.debugDescription)
    XCTAssertTrue(booking("Withdrawal", amount: "17,27").exists)
    tap(booking("Inbound Delivery", amount: "27,81"), in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Transaction details")
    XCTAssertFalse(app.buttons["phone.booking.counterpart"].exists)
  }

  @MainActor
  func testInvestmentPlanGeneratesLinkedBookingAndKeepsItOnDeletion() {
    continueAfterFailure = false
    let app = launch(importFixtures: ["COCKPIT_TEST_PLANNING_DATE": "2025-06-30"])
    importExample(app)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.plans"], in: app)
    tap(app.buttons["Add Investment Plan"], in: app)
    let name = app.textFields["Name"]
    tap(name, in: app)
    name.typeText("Monthly transfer\n")
    tap(app.buttons["phone.plan.type"].firstMatch, in: app)
    app.buttons["Deposit"].tap()
    tap(app.buttons["phone.plan.account"].firstMatch, in: app)
    app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Synthetisches Konto")).firstMatch.tap()
    let amount = app.textFields["Amount in account currency"]
    tap(amount, in: app)
    amount.typeText("42")
    tap(app.buttons["Save"], in: app)

    let plan = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Monthly transfer")).firstMatch
    tap(plan, in: app)
    tap(app.buttons["Generate plan transactions"], in: app)
    tap(app.buttons["Check due dates"], in: app)
    tap(app.buttons["Generate plan transactions"], in: app)
    let booking = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "42,00")).firstMatch
    tap(booking, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Transaction details")
    app.buttons["Back"].tap()
    tap(app.buttons["Edit"], in: app)
    tap(app.buttons["Delete investment plan …"], in: app)
    app.sheets.buttons["Delete"].tap()
    XCTAssertTrue(app.buttons["Add Investment Plan"].waitForExistence(timeout: 10))
    XCTAssertFalse(plan.exists)

    openJournal(app)
    assertJournalAmount("42,00", in: app)
  }
}
