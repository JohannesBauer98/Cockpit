#if DEBUG
@testable import AppSession
@testable import CockpitPhoneUI
@testable import MarketDataState
import PortfolioCore
import PortfolioMarketData
import PortfolioPersistence
#endif
import UIKit
import XCTest

final class CockpitPhoneUITests: XCTestCase {
  @MainActor
  func testPageHeadersOmitPortfolioName() {
    continueAfterFailure = false
    for (language, overview, securities, search, back) in [
      ("en", "Overview", "Securities", "Search", "Back"),
      ("de", "Übersicht", "Wertpapiere", "Suchen", "Zurück"),
    ] {
      let app = launch(language: language)
      importExample(app)
      let title = app.staticTexts["phone.page.title"]
      let portfolioSubtitle = app.staticTexts["synthetic"].firstMatch
      XCTAssertTrue(title.wait(for: \.label, toEqual: overview, timeout: 10))
      let overviewX = title.frame.minX
      XCTAssertFalse(portfolioSubtitle.exists)
      tap(app.buttons["phone.tab.securities"], in: app)
      XCTAssertEqual(title.label, securities)
      XCTAssertFalse(portfolioSubtitle.exists)
      tap(app.buttons[search], in: app)
      XCTAssertEqual(title.label, search)
      XCTAssertEqual(app.buttons[back].frame.minX, overviewX, accuracy: 1)
      XCTAssertLessThanOrEqual(app.buttons[back].frame.maxX, title.frame.minX)
      XCTAssertFalse(portfolioSubtitle.exists)
      tap(app.buttons[back], in: app)
      XCTAssertEqual(title.label, securities)
      openPortfolioSwitcher(app)
      XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@",
        "phone.portfolio.recent", "synthetic")).firstMatch.exists)
    }
  }

  @MainActor
  func testPageTitleTypographyAcrossAllSections() {
    continueAfterFailure = false
    let app = launch(openExample: true)
    let title = app.staticTexts["phone.page.title"]
    XCTAssertTrue(app.buttons["phone.tab.more"].waitForExistence(timeout: 15))
    let lineHeight = UIFont.preferredFont(forTextStyle: .title2).lineHeight

    XCTAssertTrue(title.wait(for: \.label, toEqual: "Overview", timeout: 10))
    let overview = title.frame

    func checkTitle(_ expected: String) {
      XCTAssertTrue(title.wait(for: \.label, toEqual: expected, timeout: 10), expected)
      let frame = title.frame
      XCTAssertEqual(frame.height, lineHeight, accuracy: 1.5, expected)
      if ["Performance", "Securities", "More", "Allocation"].contains(expected) {
        XCTAssertEqual(frame.midY, overview.midY, accuracy: 1, expected)
      }
      let back = app.buttons["phone.header.back"]
      let search = app.buttons["Search"].firstMatch.frame
      if back.exists {
        XCTAssertEqual(back.frame.minX, overview.minX, accuracy: 1, expected)
        XCTAssertTrue(back.frame.maxX <= frame.minX || back.frame.maxY <= frame.minY, expected)
      } else {
        XCTAssertEqual(frame.minX, overview.minX, accuracy: 1, expected)
      }
      XCTAssertTrue(frame.maxX <= search.minX || frame.minY >= search.maxY, expected)
    }

    checkTitle("Overview")
    tap(app.buttons["phone.tab.performance"], in: app)
    checkTitle("Performance")
    tap(app.buttons["phone.tab.securities"], in: app)
    checkTitle("Securities")
    tap(app.buttons["phone.tab.more"], in: app)
    checkTitle("More")
    for (id, name) in [
      ("transactions", "Transactions"), ("accounts", "Accounts"), ("groups", "Account Groups"),
      ("watchlists", "Watchlists"), ("plans", "Investment Plans"), ("dashboards", "Dashboards"),
      ("allocation", "Allocation"), ("payments", "Payments"), ("trades", "Trades"),
      ("currencies", "Currencies"), ("transfer", "Import & Export"), ("settings", "Settings"),
    ] {
      tap(app.buttons["phone.section." + id], in: app)
      checkTitle(name)
      tap(app.buttons["Back"], in: app)
    }
  }

  @MainActor
  func testPageTitleScalesBelowActionsAtAccessibilitySize() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--phone-scene", "groups", "-interfaceLanguage", "de",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"]
    app.launch()
    let title = app.staticTexts["phone.page.title"]
    XCTAssertTrue(title.waitForExistence(timeout: 15))
    XCTAssertGreaterThan(title.frame.height, UIFont.preferredFont(forTextStyle: .title2).lineHeight)
    XCTAssertGreaterThanOrEqual(title.frame.minY, app.buttons["phone.privacy"].frame.maxY)
    XCTAssertTrue(app.frame.contains(title.frame))
  }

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
    let selection = app.buttons["phone.journal.select"]
    XCTAssertLessThanOrEqual(filters.frame.maxY, month.frame.minY)
    XCTAssertLessThanOrEqual(selection.frame.maxY, month.frame.minY)
    tap(filters, in: app)
    tap(app.buttons["phone.journal.sort"], in: app)
    tap(app.buttons["Amount"], in: app)
    XCTAssertTrue(month.waitForNonExistence(timeout: 10))
    tap(app.buttons["Reset filters"], in: app)
    tap(filters, in: app)
    XCTAssertTrue(month.waitForExistence(timeout: 10))

    let actions = app.buttons["phone.journal.actions"]
    XCTAssertFalse(actions.exists)

    tap(selection, in: app)
    let dividend = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Dividend", "12,34")).firstMatch
    let fee = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Fees", "1,23")).firstMatch
    tap(dividend, in: app)
    // The selection bar pushes the fee row down as it appears.
    XCTAssertTrue(actions.waitForExistence(timeout: 10))
    tapSettledRow(fee, in: app)
    XCTAssertTrue(dividend.isSelected)
    XCTAssertTrue(fee.isSelected)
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
    let cancel = app.buttons["Cancel"]
    XCTAssertLessThan(cancel.frame.midX, app.frame.midX)
    XCTAssertGreaterThan(app.buttons["chart.period.apply"].frame.midX, app.frame.midX)
    tap(cancel, in: app)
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

  @MainActor
  func testGlobalSearchOpensPortfoliosAndTransactionsWithoutExposingHiddenAmounts() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    tap(app.buttons["Search"], in: app)
    let search = app.textFields["Search in this portfolio"]
    tap(search, in: app)
    search.typeText("Synthetisches Depot\n")
    let depot = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Synthetisches Depot")).firstMatch
    tap(depot, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Portfolio details")
    tap(app.buttons["Back"], in: app)
    tap(search, in: app)
    search.typeText("12,34\n")
    let booking = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@",
      "Dividend", "12,34")).firstMatch
    tap(booking, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Transaction details")
    tap(app.buttons["Back"], in: app)
    tap(app.buttons["phone.privacy"], in: app)
    tap(search, in: app)
    search.typeText("12,34\n")
    XCTAssertTrue(app.staticTexts["No Results"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(booking.exists)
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
    XCTAssertLessThan(history.frame.minY, record.frame.minY)
    XCTAssertLessThan(record.frame.minY, plan.frame.minY)
    tap(record, in: app)
    tap(app.buttons["Sell"], in: app)
    XCTAssertTrue(accessibilityText(app.buttons["phone.booking.owner"]).contains("Synthetisches Depot"))
    XCTAssertTrue(accessibilityText(app.buttons["phone.booking.type"]).contains("Sell"))
    XCTAssertTrue(accessibilityText(app.buttons["phone.booking.security"]).contains("Synthetische Beispielaktie"))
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
  func testLongSecurityNameScrollsWithoutMovingHeaderControls() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--phone-scene", "security-detail-long-name", "-interfaceLanguage", "en"]
    app.launch()
    let title = app.staticTexts["phone.page.title"]
    XCTAssertTrue(title.waitForExistence(timeout: 15))
    XCTAssertEqual(title.label, "Berkshire Hathaway Inc. Class B — Synthetic Example")
    let back = app.buttons["Back"].frame
    let search = app.buttons["Search"].frame
    let privacy = app.buttons["phone.privacy"]
    let eye = privacy.frame
    let record = app.buttons["phone.record-transaction"]
    XCTAssertTrue(record.exists)
    let plus = record.frame
    XCTAssertLessThanOrEqual(title.frame.height, back.height)
    XCTAssertEqual(back.minX, app.frame.minX + 16, accuracy: 1)
    XCTAssertLessThanOrEqual(back.maxX, title.frame.minX)
    XCTAssertLessThanOrEqual(title.frame.maxX, search.minX)
    XCTAssertGreaterThanOrEqual(plus.minX, eye.maxX)

    let viewport = title.frame
    let screenWidth = app.frame.width
    func titlePixels(in screenshot: XCUIScreenshot) -> Data? {
      guard let image = screenshot.image.cgImage else { return nil }
      let scale = CGFloat(image.width) / screenWidth
      let crop = viewport.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
      return image.cropping(to: crop).flatMap { UIImage(cgImage: $0).pngData() }
    }
    let first = XCUIScreen.main.screenshot()
    let initial = try? XCTUnwrap(titlePixels(in: first))
    XCTAssertNotNil(initial)
    var moved: XCUIScreenshot?
    for _ in 0..<10 {
      Thread.sleep(forTimeInterval: 0.45)
      let frame = XCUIScreen.main.screenshot()
      if let pixels = titlePixels(in: frame), pixels != initial {
        moved = frame
        break
      }
    }
    XCTAssertNotNil(moved, "The long name should move inside its one-line viewport")
    XCTAssertEqual(privacy.frame, eye)
    XCTAssertEqual(record.frame, plus)
    XCTAssertEqual(app.buttons["Back"].frame, back)
    for (name, screenshot) in [("Long title before moving", first), ("Long title after moving", moved ?? first)] {
      let attachment = XCTAttachment(screenshot: screenshot)
      attachment.name = name
      attachment.lifetime = .keepAlways
      add(attachment)
    }
  }

  @MainActor
  func testBookingSelectionsKeepLongNamesInOneRowAtAccessibilityTextSize() {
    continueAfterFailure = false
    let app = XCUIApplication()

    func launch(_ scene: String) {
      if app.state != .notRunning { app.terminate() }
      app.launchArguments = ["--phone-scene", scene, "-interfaceLanguage", "en",
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"]
      app.launch()
    }

    func selection(_ identifier: String, title: String, value: String) -> XCUIElement {
      let element = app.buttons[identifier].firstMatch
      XCTAssertTrue(element.waitForExistence(timeout: 15), app.debugDescription)
      XCTAssertTrue(element.label.contains(title), accessibilityText(element))
      XCTAssertEqual(element.value as? String, value, accessibilityText(element))
      XCTAssertGreaterThanOrEqual(element.frame.minX, app.frame.minX - 1)
      XCTAssertLessThanOrEqual(element.frame.maxX, app.frame.maxX + 1)
      return element
    }

    func precedes(_ upper: XCUIElement, _ lower: XCUIElement, _ message: String) {
      XCTAssertLessThanOrEqual(upper.frame.maxY, lower.frame.minY + 1, message + "\n" + app.debugDescription)
    }

    func attach(_ name: String) {
      let attachment = XCTAttachment(screenshot: app.screenshot())
      attachment.name = name
      attachment.lifetime = .keepAlways
      add(attachment)
    }

    launch("booking-deposit-long-name")
    let depositOwner = selection("phone.booking.owner", title: "Account or portfolio",
      value: "Synthetic reserve account for long-name testing")
    let depositDate = app.datePickers.firstMatch
    XCTAssertTrue(depositDate.waitForExistence(timeout: 10), app.debugDescription)
    precedes(depositOwner, depositDate, "The long Deposit owner must not overlap the date row.")
    let depositOwnerHeight = depositOwner.frame.height
    attach("Deposit with a long account at Accessibility Medium")

    launch("test-booking-account-line-break")
    let multilineOwner = selection("phone.booking.owner", title: "Account or portfolio", value: "A\nB")
    XCTAssertEqual(multilineOwner.frame.height, depositOwnerHeight, accuracy: 1)

    launch("booking-buy-long-owner")
    let buyOwner = selection("phone.booking.owner", title: "Account or portfolio",
      value: "Synthetic retirement portfolio for long-name testing")
    let buyDate = app.datePickers.firstMatch
    XCTAssertTrue(buyDate.waitForExistence(timeout: 10), app.debugDescription)
    let emptySecurity = selection("phone.booking.security", title: "Security", value: "None")
    let referenceAccount = selection("phone.booking.reference-account", title: "Reference Account",
      value: "None")
    precedes(buyOwner, buyDate, "The long Buy owner must not overlap the date row.")
    precedes(buyDate, emptySecurity, "The date and security rows must stay separate.")
    precedes(emptySecurity, referenceAccount, "The empty security and reference account rows must stay separate.")
    let emptySecurityHeight = emptySecurity.frame.height
    let emptyReferenceHeight = referenceAccount.frame.height
    attach("Buy with a long portfolio and empty selections at Accessibility Medium")

    launch("booking-buy-long-security")
    let longSecurity = selection("phone.booking.security", title: "Security",
      value: "Synthetic global equity fund for long-name testing")
    let longReference = selection("phone.booking.reference-account", title: "Reference Account",
      value: "Synthetic settlement account for long-name testing")
    precedes(longSecurity, longReference, "Long Buy selections must remain in distinct rows.")
    XCTAssertEqual(longSecurity.frame.height, emptySecurityHeight, accuracy: 1)
    XCTAssertEqual(longReference.frame.height, emptyReferenceHeight, accuracy: 1)
    attach("Buy with long security and reference account at Accessibility Medium")

    tap(longSecurity, in: app)
    tap(app.buttons["None"].firstMatch, in: app)
    XCTAssertEqual(longSecurity.value as? String, "None")
    tap(longSecurity, in: app)
    let fund = "Synthetic global equity fund for long-name testing"
    tap(app.buttons[fund].firstMatch, in: app)
    XCTAssertEqual(longSecurity.value as? String, fund)
  }

  @MainActor
  func testSecurityChartFollowsTouchAndChangesOnlyItsPeriod() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    assertExampleSecurity(app)
    let period = app.buttons["phone.security.quote-period"]
    let plot = app.descendants(matching: .any)["chart.price-history.plot"].firstMatch
    let date = app.staticTexts["phone.security.chart-date"]
    XCTAssertTrue(plot.waitForExistence(timeout: 10))
    XCTAssertEqual(period.value as? String, "6 months")
    let left = plot.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.5))
    let right = plot.coordinate(withNormalizedOffset: CGVector(dx: 0.87, dy: 0.5))
    right.press(forDuration: 0.05, thenDragTo: left)
    let early = date.label
    let inspection = XCTAttachment(screenshot: app.screenshot())
    inspection.name = "Security price chart after dragging to an earlier quote"
    inspection.lifetime = .keepAlways
    add(inspection)
    left.press(forDuration: 0.05, thenDragTo: right)
    XCTAssertNotEqual(date.label, early)
    tap(period, in: app)
    tap(app.buttons["1 month"], in: app)
    XCTAssertEqual(period.value as? String, "1 month")
    tap(period, in: app)
    tap(app.buttons["Custom period"], in: app)
    XCTAssertTrue(app.datePickers["chart.period.from"].firstMatch.waitForExistence(timeout: 10))
    XCTAssertTrue(app.datePickers["chart.period.to"].firstMatch.exists)
    tap(app.buttons["chart.period.apply"], in: app)
    XCTAssertTrue((period.value as? String)?.hasPrefix("Custom period:") == true)
    tap(period, in: app)
    tap(app.buttons["1 month"], in: app)
    tap(app.buttons["phone.privacy"], in: app)
    XCTAssertFalse(plot.exists)
    XCTAssertEqual(app.staticTexts["phone.security.chart-value"].label, "Value hidden")
    tap(app.buttons["phone.privacy"], in: app)
    tap(app.buttons["Overview"], in: app)
    XCTAssertEqual(app.buttons["phone.overview.period"].value as? String, "1 year")
  }

  @MainActor
  func testHoldingsSearchAndReportSettings() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    tap(app.buttons["phone.tab.securities"], in: app)
    XCTAssertFalse(app.buttons["Provider search"].exists)
    tap(app.buttons["Holdings"], in: app)
    let holding = app.buttons["phone.holding.11111111-1111-4111-8111-111111111111"]
    XCTAssertTrue(holding.waitForExistence(timeout: 15))
    XCTAssertTrue(app.staticTexts["phone.holdings.scope"].label.contains("Entire Portfolio"))
    let filter = app.buttons["phone.holdings.filters"]
    tap(filter, in: app)
    tap(app.buttons["Report settings"], in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Report settings")
    XCTAssertFalse(app.buttons["phone.settings.privacy-policy"].exists)
    tap(app.buttons["Back"], in: app)
    XCTAssertTrue(holding.waitForExistence(timeout: 10))
    let search = app.textFields["Search Securities or Portfolios"]
    tap(search, in: app)
    search.typeText("nonexistent position")
    XCTAssertTrue(holding.waitForNonExistence(timeout: 10))
    tap(app.buttons["Clear search"], in: app)
    XCTAssertTrue(holding.waitForExistence(timeout: 10))
  }

  @MainActor
  func testPortfolioShowsLoadingBeforeOpening() {
    continueAfterFailure = false
    let app = launch(observeFileLoading: true)
    tap(app.buttons["phone.portfolio.example"], in: app)
    let loading = app.descendants(matching: .any).matching(identifier: "phone.portfolio.loading").firstMatch
    XCTAssertTrue(loading.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertFalse(app.buttons["phone.portfolio.example"].exists)
    XCTAssertTrue(loading.waitForNonExistence(timeout: 15))
    XCTAssertTrue(app.buttons["phone.privacy"].waitForExistence(timeout: 10))
  }

  @MainActor
  func testMarketFreshnessShowsTheQuoteDateUsedForValuation() {
    continueAfterFailure = false
    let app = launch(marketData: true)
    importExample(app)
    XCTAssertTrue(app.descendants(matching: .any)["chart.wealth.plot"].firstMatch.waitForExistence(timeout: 15))
    tap(app.buttons["phone.overview.period"], in: app)
    tap(app.buttons["Report settings"], in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Report settings")
    XCTAssertFalse(app.buttons["phone.settings.privacy-policy"].exists)
    let recalculate = app.buttons["phone.report.recalculate"]
    tap(recalculate, in: app)
    XCTAssertTrue(recalculate.wait(for: \.isEnabled, toEqual: true, timeout: 15))
    tap(app.buttons["Overview"], in: app)
    XCTAssertFalse(app.buttons["Data freshness"].exists)
    tap(app.buttons["More"], in: app)
    tap(app.buttons["phone.section.settings"], in: app)
    tap(app.buttons["phone.settings.market-data"], in: app)
    XCTAssertTrue(app.staticTexts["phone.page.title"].wait(for: \.label, toEqual: "Data freshness", timeout: 10))
    XCTAssertTrue(app.staticTexts["Security quotes"].waitForExistence(timeout: 15), app.debugDescription)
    tap(app.buttons["Data dates"].firstMatch, in: app)
    let quote = app.buttons["phone.market-data.quote.11111111-1111-4111-8111-111111111111"]
    XCTAssertTrue(quote.waitForExistence(timeout: 10))
    XCTAssertTrue(quote.label.contains("30/06/2025"), quote.label)
    tap(quote, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Synthetische Beispielaktie")

    tap(app.buttons["Edit"], in: app)
    tap(app.buttons["Quote Source"], in: app)
    let skip = app.switches["phone.security.skip-quote-updates"]
    tap(skip, in: app)
    tap(app.buttons["Save"], in: app)
    XCTAssertTrue(app.buttons["phone.security.quotes"].waitForExistence(timeout: 10))
    tap(app.buttons["Edit"], in: app)
    tap(app.buttons["Quote Source"], in: app)
    XCTAssertEqual(skip.value as? String, "1")
    tap(app.buttons["Cancel"], in: app)
    tap(app.buttons["More"], in: app)
    tap(app.buttons["phone.section.settings"], in: app)
    tap(app.buttons["phone.settings.market-data"], in: app)
    let status = app.descendants(matching: .any)
      .matching(NSPredicate(format: "label BEGINSWITH %@", "No market data required")).firstMatch
    XCTAssertTrue(status.waitForExistence(timeout: 10))
    XCTAssertFalse(quote.exists)
  }

  @MainActor
  func testIndexCurrencyRepairReviewsAndCorrectsUnbookedYahooIndex() {
    continueAfterFailure = false
    let app = launch(marketData: true)
    importExample(app)
    tap(app.buttons["phone.tab.securities"], in: app)
    tap(app.buttons["Add security"], in: app)
    let name = app.textFields["Name"]
    tap(name, in: app)
    name.typeText("Synthetic Yahoo index\n")
    let ticker = app.textFields["Ticker"]
    tap(ticker, in: app)
    ticker.typeText("^GSPC\n")
    // Start with a manual EUR index to exercise the legacy currency-repair workflow.
    tap(app.buttons["Quote Source"], in: app)
    tap(app.buttons["phone.security.historical-provider"], in: app)
    tap(app.buttons["Manual"], in: app)
    tap(app.buttons["Save"], in: app)
    let index = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Synthetic Yahoo index")).firstMatch
    tap(index, in: app)
    tap(app.buttons["Edit"], in: app)
    tap(app.buttons["Quote Source"], in: app)
    tap(app.buttons["phone.security.historical-provider"], in: app)
    tap(app.buttons["Yahoo Finance"], in: app)
    tap(app.buttons["Save"], in: app)
    tap(app.buttons["Correct index currency …"], in: app)
    tap(app.buttons["phone.index.treatment"], in: app)
    tap(app.buttons["Values are already USD"], in: app)
    let apply = app.buttons["phone.index.apply"]
    tap(apply, in: app)
    XCTAssertTrue(app.staticTexts["Correction preview"].waitForExistence(timeout: 10), app.debugDescription)
    tap(apply, in: app)
    XCTAssertTrue(app.staticTexts["phone.page.title"].waitForExistence(timeout: 10))
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Synthetic Yahoo index")
    XCTAssertFalse(app.buttons["Correct index currency …"].exists)
    tap(app.buttons["Edit"], in: app)
    XCTAssertEqual(app.textFields["Currency"].value as? String, "USD")
  }

  @MainActor
  func testCloseAndReopenPortfolioFromTheRecentList() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    openPortfolioSwitcher(app)
    tap(app.buttons["phone.portfolio.close"], in: app)
    XCTAssertTrue(app.buttons["phone.privacy"].waitForNonExistence(timeout: 10))
    tap(app.buttons["phone.portfolio.recent"].firstMatch, in: app)
    XCTAssertTrue(app.buttons["phone.privacy"].waitForExistence(timeout: 15))
    openPortfolioSwitcher(app)
    tap(app.buttons["phone.portfolio.recent-actions"].firstMatch, in: app)
    tap(app.buttons["Remove from List"], in: app)
    XCTAssertFalse(app.buttons["phone.portfolio.recent"].exists)
    tap(app.buttons["Back"], in: app)
    XCTAssertTrue(app.buttons["phone.privacy"].exists)
  }

  @MainActor
  func testFirstRunGuideCanBeReplayedAndOpensTheRelevantScreen() {
    continueAfterFailure = false
    let app = launch(reportDate: "2025-06-30")
    let progress = app.descendants(matching: .any).matching(identifier: "phone.tour.progress").firstMatch
    let next = app.buttons["phone.tour.next"]
    func check(_ step: Int, _ title: String) {
      XCTAssertEqual(progress.label, "Step \(step) of 6")
      XCTAssertEqual(app.staticTexts["phone.page.title"].label, title)
      XCTAssertTrue(next.isHittable)
    }

    tap(app.buttons["Get started"], in: app)
    check(1, "Portfolios")
    tap(next, in: app)
    check(2, "Portfolios")
    tap(app.buttons["phone.tour.previous"], in: app)
    check(1, "Portfolios")
    tap(app.buttons["phone.tour.skip"], in: app)
    importExample(app)

    tap(app.buttons["More"], in: app)
    tap(app.buttons["phone.section.settings"], in: app)
    tap(app.buttons["Get started"], in: app)
    check(1, "Overview")
    tap(next, in: app)
    check(2, "Portfolios")
    XCTAssertTrue(app.buttons["New portfolio"].isHittable)
    tap(next, in: app)
    check(3, "Overview")
    let plot = app.descendants(matching: .any)["chart.wealth.plot"].firstMatch
    XCTAssertTrue(plot.waitForExistence(timeout: 10))
    plot.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).press(forDuration: 0.05,
      thenDragTo: plot.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
    XCTAssertTrue(app.descendants(matching: .any)["chart.wealth.detail"].firstMatch.waitForExistence(timeout: 5))
    tap(next, in: app)
    check(4, "Import & Export")
    tap(app.buttons["phone.import.pdf"], in: app)
    XCTAssertFalse(progress.exists)
    tap(app.buttons["phone.header.back"], in: app)
    check(4, "Import & Export")
    tap(next, in: app)
    check(5, "Allocation")
    tap(app.buttons["Classifications"], in: app)
    XCTAssertTrue(app.buttons["New Classification"].exists)
    tap(next, in: app)
    check(6, "Overview")
    let eye = app.buttons["phone.privacy"]
    XCTAssertTrue(eye.isHittable, app.debugDescription)
    eye.tap()
    XCTAssertEqual(app.buttons["phone.privacy"].label, "Show Values")
    tap(next, in: app)
    XCTAssertFalse(progress.exists)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Settings")
  }

  @MainActor
  func testLiveTourWithoutPortfolioDisablesImportAndCanOpenExample() {
    continueAfterFailure = false
    let app = launch()
    let next = app.buttons["phone.tour.next"]
    tap(app.buttons["Get started"], in: app)
    for _ in 0..<3 { tap(next, in: app) }
    XCTAssertFalse(app.buttons["phone.import.pdf"].isEnabled)
    tap(next, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Allocation")
    tap(next, in: app)
    tap(next, in: app)
    XCTAssertFalse(next.exists)
    tap(app.buttons["Get started"], in: app)
    tap(next, in: app)
    tap(app.buttons["phone.portfolio.example"], in: app)
    XCTAssertTrue(app.buttons["phone.privacy"].waitForExistence(timeout: 15))
    XCTAssertEqual(app.staticTexts["phone.tour.progress"].firstMatch.label, "Step 3 of 6")
  }

  @MainActor
  func testLiveTourGermanLargeText() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--phone-scene", "onboarding", "-interfaceLanguage", "de",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"]
    app.launch()
    let progress = app.staticTexts["phone.tour.progress"].firstMatch
    XCTAssertTrue(progress.waitForExistence(timeout: 15))
    for step in 1...6 {
      XCTAssertEqual(progress.label, "Schritt \(step) von 6")
      let next = app.buttons["phone.tour.next"]
      if !next.isHittable { app.scrollViews.containing(.button, identifier: "phone.tour.next").firstMatch.swipeUp() }
      XCTAssertTrue(next.isHittable)
      next.tap()
    }
    XCTAssertFalse(progress.exists)
  }

  @MainActor
  func testSampleImportAndReopen() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    openPortfolioSwitcher(app)
    tap(app.buttons["New portfolio"], in: app)
    let name = app.textFields["Portfolio name"]
    tap(name, in: app)
    name.typeText("Other portfolio")
    tap(app.buttons["Create portfolio"], in: app)
    XCTAssertTrue(app.buttons["phone.overview.first-account"].waitForExistence(timeout: 15))

    openPortfolioSwitcher(app)
    let example = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@",
      "phone.portfolio.recent", "synthetic")).firstMatch
    tap(example, in: app)
    assertExampleSecurity(app)

    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["phone.privacy"].waitForExistence(timeout: 15))
    XCTAssertFalse(app.buttons["phone.portfolio.recent"].exists)
    assertExampleSecurity(app)
  }

  @MainActor
  func testBackupRoundTripThroughFiles() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    addDeposit("83.42", in: app)
    openTransfer(app)
    let backup = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Database backup")).firstMatch
    tap(backup, in: app)

    let folder = saveExportInLocalFiles(app, prefix: "Cockpit-Test")
    let exported = app.descendants(matching: .any).matching(identifier: "phone.export.saved").firstMatch
    XCTAssertTrue(exported.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(exported.label.contains("Cockpit-Backup.sqlite"), exported.label)

    app.buttons["Overview"].tap()
    openPortfolioSwitcher(app)
    tap(app.buttons["New portfolio"], in: app)
    let blankName = app.textFields["Portfolio name"]
    tap(blankName, in: app)
    blankName.typeText("Blank before restore")
    tap(app.buttons["Create portfolio"], in: app)
    XCTAssertTrue(app.buttons["phone.overview.first-account"].waitForExistence(timeout: 15))

    openTransfer(app)
    let record = app.buttons["phone.record-transaction"]
    tap(app.buttons["phone.import.restore-backup"], in: app)
    pickBackup(app, folder: folder)
    XCTAssertTrue(app.buttons["phone.backup.apply"].waitForExistence(timeout: 15), app.debugDescription)
    app.buttons["Cancel"].tap()
    XCTAssertTrue(record.wait(for: \.isEnabled, toEqual: false, timeout: 10))

    tap(app.buttons["phone.import.restore-backup"], in: app)
    pickBackup(app, folder: folder)
    tap(app.buttons["phone.backup.apply"], in: app)
    XCTAssertTrue(record.wait(for: \.isEnabled, toEqual: true, timeout: 15))
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.settings"], in: app)
    tap(app.buttons["History"], in: app)
    let undo = app.buttons["Undo Last Change"]
    let redo = app.buttons["Redo Change"]
    tap(undo, in: app)
    XCTAssertTrue(record.wait(for: \.isEnabled, toEqual: false, timeout: 10))
    tap(redo, in: app)
    XCTAssertTrue(record.wait(for: \.isEnabled, toEqual: true, timeout: 10))
    tap(undo, in: app)
    XCTAssertTrue(record.wait(for: \.isEnabled, toEqual: false, timeout: 10))

    app.buttons["Overview"].tap()
    openPortfolioSwitcher(app)
    tap(app.buttons["Open a backup"], in: app)
    pickBackup(app, folder: folder)
    XCTAssertTrue(record.wait(for: \.isEnabled, toEqual: true, timeout: 15))
    openJournal(app)
    assertJournalAmount("83,42", in: app)
  }

  @MainActor
  func testLinkedPortfolioSavesBackToSelectedFile() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    openTransfer(app)
    let backup = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Database backup")).firstMatch
    tap(backup, in: app)
    let folder = saveExportInLocalFiles(app, prefix: "Cockpit-Linked")
    let exported = app.descendants(matching: .any).matching(identifier: "phone.export.saved").firstMatch
    XCTAssertTrue(exported.waitForExistence(timeout: 10), app.debugDescription)

    openPortfolioSwitcher(app)
    tap(app.buttons["phone.portfolio.link"], in: app)
    pickBackup(app, folder: folder)
    let title = app.staticTexts["phone.page.title"]
    XCTAssertTrue(title.wait(for: \.label, toEqual: "Overview", timeout: 15))
    addDeposit("71.28", in: app)
    assertJournalAmount("71,28", in: app)
    tap(app.buttons["phone.tab.more"], in: app)
    tap(app.buttons["phone.section.settings"], in: app)
    let saved = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Saved to linked file")).firstMatch
    XCTAssertTrue(saved.waitForExistence(timeout: 25), app.debugDescription)

    openPortfolioSwitcher(app)
    tap(app.buttons["phone.portfolio.close"], in: app)
    XCTAssertTrue(app.buttons["phone.portfolio.link"].waitForExistence(timeout: 10))
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["phone.privacy"].waitForExistence(timeout: 15))
    openJournal(app)
    assertJournalAmount("71,28", in: app)
  }

  @MainActor
  func testLinkedConflictPreservesExternalBookingAndRecoversLocalBookingAfterRelaunch() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--phone-test-session", UUID().uuidString, "--phone-test-linked-conflict",
                           "-interfaceLanguage", "en", "-AppleLanguages", "(en)"]
    app.launch()
    XCTAssertTrue(app.buttons["phone.privacy"].waitForExistence(timeout: 15))
    addDeposit("71.28", in: app)
    let conflict = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@",
      "The linked file has a newer or conflicting version.")).firstMatch
    XCTAssertTrue(conflict.waitForExistence(timeout: 20), app.debugDescription)

    reopenPortfolio(app)
    openJournal(app)
    func bookings(_ amount: String) -> XCUIElementQuery {
      app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Deposit", amount))
    }
    XCTAssertTrue(bookings("32,19").firstMatch.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(bookings("71,28").count, 0)
    openPortfolioSwitcher(app)
    let recovery = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@",
      "phone.portfolio.recent", "Recovered changes: Shared")).firstMatch
    tap(recovery, in: app)
    XCTAssertTrue(app.buttons["phone.tab.more"].waitForExistence(timeout: 15))
    openJournal(app)
    XCTAssertTrue(bookings("71,28").firstMatch.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(bookings("71,28").count, 1)
    XCTAssertEqual(bookings("32,19").count, 0)
  }

  @MainActor
  func testPortfolioExportCanBeCancelledAndRetried() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    openTransfer(app)
    // Exercise a first export immediately after opening a portfolio, then
    // cancellation and a different format on the same presentation host.
    for title in ["Database backup", "Export PP XML", "Database backup"] {
      let export = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
      tap(export, in: app)
      cancelFilesPicker(app)
      XCTAssertTrue(app.buttons["phone.tab.more"].waitForExistence(timeout: 10))
      XCTAssertTrue(app.buttons["phone.tab.more"].isHittable, app.debugDescription)
      XCTAssertFalse(app.descendants(matching: .any)["phone.export.saved"].exists,
        "Cancelling must not report that a file was saved")
      XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Import & Export")
    }
    openJournal(app)
    assertJournalAmount("12,34", in: app)
  }

  @MainActor
  private func cancelFilesPicker(_ app: XCUIApplication) {
    let picker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"].firstMatch
    XCTAssertTrue(picker.waitForExistence(timeout: 20), app.debugDescription)
    // Compact system pickers put Cancel in the overflow menu. The host's
    // non-button Cancel element at the same position only opens that menu.
    let cancel = app.buttons["Cancel"].firstMatch
    if !cancel.isHittable {
      let overflow = app.buttons.matching(NSPredicate(format: "identifier IN %@",
        ["TopOverflowBarButtonItem", "BottomOverflowBarButtonItem"])).firstMatch
      XCTAssertTrue(overflow.waitForExistence(timeout: 10), app.debugDescription)
      overflow.tap()
    }
    XCTAssertTrue(cancel.waitForExistence(timeout: 10), app.debugDescription)
    cancel.tap()
    XCTAssertTrue(picker.waitForNonExistence(timeout: 15), app.debugDescription)
  }

  @MainActor
  private func saveExportInLocalFiles(_ app: XCUIApplication, prefix: String) -> String {
    openLocalFiles(app)
    let folder = prefix + "-" + UUID().uuidString.prefix(8)
    let overflow = app.buttons.matching(NSPredicate(format: "identifier IN %@",
      ["TopOverflowBarButtonItem", "BottomOverflowBarButtonItem"])).firstMatch
    // Files can present a naming alert or edit the new cell inline. Never type
    // into the export filename field while waiting for the folder editor.
    let alert = app.alerts["New Folder"]
    let inline = app.descendants(matching: .any).matching(identifier: "DOC.inlineRenameField").firstMatch
    func requestFolder() -> XCTWaiter.Result {
      XCTAssertTrue(overflow.wait(for: \.isHittable, toEqual: true, timeout: 10), app.debugDescription)
      overflow.tap()
      let newFolder = app.buttons["New Folder"].firstMatch
      XCTAssertTrue(newFolder.wait(for: \.isHittable, toEqual: true, timeout: 10), app.debugDescription)
      newFolder.tap()
      let editor = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
        inline.exists || alert.textFields.firstMatch.exists
      }, object: nil)
      return XCTWaiter.wait(for: [editor], timeout: 20)
    }

    // Files can leave an empty untitled folder with no editor. If a new
    // placeholder appears, ask once for a fresh editor without touching
    // any existing folders on the reusable test simulator.
    let placeholders = app.collectionViews.cells.matching(NSPredicate(
      format: "label MATCHES[c] %@", "untitled folder( [0-9]+)?, 0 items"
    ))
    let existing = Set(placeholders.allElementsBoundByIndex.map(\.identifier))
    var result = requestFolder()
    if result == .timedOut, !inline.exists, !alert.exists, overflow.isHittable,
       placeholders.allElementsBoundByIndex.contains(where: { !existing.contains($0.identifier) }) {
      result = requestFolder()
    }
    guard result == .completed else {
      XCTFail("Files did not present a folder editor. " + app.debugDescription)
      return folder
    }
    if alert.exists {
      alert.textFields.firstMatch.typeText(folder)
      alert.buttons["Create"].tap()
    } else {
      inline.typeText(folder + "\n")
    }
    let currentFolder = app.navigationBars.descendants(matching: .any)
      .matching(NSPredicate(format: "label BEGINSWITH %@", folder)).firstMatch
    if !currentFolder.waitForExistence(timeout: 5) {
      let location = app.collectionViews.cells.matching(NSPredicate(format: "label BEGINSWITH %@", folder)).firstMatch
      XCTAssertTrue(location.waitForExistence(timeout: 10), app.debugDescription)
      location.tap()
    }
    XCTAssertTrue(currentFolder.waitForExistence(timeout: 10), app.debugDescription)
    let save = app.buttons["DOCPicker.actionButton"].firstMatch
    XCTAssertTrue(save.waitForExistence(timeout: 10), app.debugDescription)
    save.tap()
    XCTAssertTrue(save.waitForNonExistence(timeout: 12), app.debugDescription)
    return folder
  }

  @MainActor
  private func pickBackup(_ app: XCUIApplication, folder: String) {
    pickSavedFile(app, folder: folder, filePrefix: "Cockpit-Backup")
  }

  @MainActor
  private func pickSavedFile(_ app: XCUIApplication, folder: String, filePrefix: String) {
    let currentFolder = app.navigationBars.descendants(matching: .any)
      .matching(NSPredicate(format: "label BEGINSWITH %@", folder)).firstMatch
    if !currentFolder.waitForExistence(timeout: 4) {
      openLocalFiles(app)
      let location = app.collectionViews.cells.matching(NSPredicate(format: "label BEGINSWITH %@", folder)).firstMatch
      XCTAssertTrue(location.waitForExistence(timeout: 10), app.debugDescription)
      location.tap()
    }
    let file = app.descendants(matching: .any).matching(NSPredicate(
      format: "label == %@ OR label BEGINSWITH %@ OR label BEGINSWITH %@",
      filePrefix, filePrefix + ".", filePrefix + ",")).firstMatch
    XCTAssertTrue(file.waitForExistence(timeout: 10), app.debugDescription)
    file.tap()
    XCTAssertTrue(currentFolder.waitForNonExistence(timeout: 15), app.debugDescription)
  }

  @MainActor
  private func openLocalFiles(_ app: XCUIApplication) {
    let navigation = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"].firstMatch
    let local = app.staticTexts["On My iPhone"].firstMatch
    let localTitle = navigation.descendants(matching: .any)
      .matching(NSPredicate(format: "identifier != %@ AND label IN %@",
        "BackButton", ["On My iPhone", "On My iPhone, Actions Menu"])).firstMatch
    XCTAssertTrue(navigation.waitForExistence(timeout: 30), app.debugDescription)
    for _ in 0..<6 {
      if localTitle.exists { return }
      if local.isHittable {
        local.tap()
        if localTitle.waitForExistence(timeout: 5) { return }
      } else if navigation.buttons["BackButton"].isHittable {
        navigation.buttons["BackButton"].tap()
      } else if app.tabBars.buttons["Browse"].isHittable {
        app.tabBars.buttons["Browse"].tap()
      } else if app.buttons["Browse"].firstMatch.isHittable {
        app.buttons["Browse"].firstMatch.tap()
      }
    }
    XCTFail("Could not open the local Files location. " + app.debugDescription)
  }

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
    XCTAssertTrue(app.staticTexts["0 selected"].exists)
    let search = app.textFields["Search for a security"]
    tap(search, in: app)
    search.typeText("Beispielaktie\n")
    tap(app.switches["Synthetische Beispielaktie"], in: app)
    XCTAssertTrue(app.staticTexts["1 selected"].waitForExistence(timeout: 5))
    tap(app.buttons["Clear search"], in: app)
    tap(search, in: app)
    search.typeText("No match\n")
    XCTAssertTrue(app.staticTexts["No matching securities"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["1 selected"].exists)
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
    XCTAssertTrue(app.staticTexts["1 selected"].waitForExistence(timeout: 5))
    tap(app.switches["Synthetische Beispielaktie"], in: app)
    XCTAssertTrue(app.staticTexts["0 selected"].exists)
    tap(app.buttons["Cancel"], in: app)
    XCTAssertTrue(member.waitForExistence(timeout: 5))
    tap(app.buttons["Edit"], in: app)
    XCTAssertTrue(app.staticTexts["1 selected"].waitForExistence(timeout: 5))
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
  func testManualQuotesSeparateLatestFromHistory() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    assertExampleSecurity(app)
    tap(app.buttons["phone.security.quotes"], in: app)
    let addHistory = app.buttons["phone.quotes.add-history"]
    tap(addHistory, in: app)
    enterQuote("123.45", in: app)
    let historical = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "123,45")).firstMatch
    XCTAssertTrue(historical.waitForExistence(timeout: 10))

    tap(app.buttons["Add latest quote"], in: app)
    enterQuote("101.9", in: app)
    let latest = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "101,9")).firstMatch
    XCTAssertTrue(latest.waitForExistence(timeout: 10))
    XCTAssertTrue(historical.exists)

    tap(addHistory, in: app)
    enterQuote("151.25", in: app)
    let replace = app.sheets.buttons["Replace Quote"]
    XCTAssertTrue(replace.waitForExistence(timeout: 10))
    replace.tap()
    XCTAssertTrue(replace.waitForNonExistence(timeout: 10))
    let updated = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "151,25")).firstMatch
    XCTAssertTrue(updated.waitForExistence(timeout: 10))
    XCTAssertFalse(historical.exists)
    tap(updated, in: app)
    XCTAssertTrue(app.staticTexts["phone.page.title"].wait(for: \.label, toEqual: "Edit historical quote", timeout: 10))
    tap(app.buttons["phone.quotes.delete"], in: app)
    app.sheets.buttons["Delete"].tap()
    XCTAssertTrue(addHistory.waitForExistence(timeout: 10))
    XCTAssertFalse(updated.exists)
    XCTAssertTrue(latest.exists)
  }

  @MainActor
  func testOnlineSecuritySearchDefaultsToYahooAndKeepsSelectedProvider() {
    continueAfterFailure = false
    let app = launch(marketData: true)
    importExample(app)
    tap(app.buttons["phone.tab.securities"], in: app)
    tap(app.buttons["phone.securities.search-online"], in: app)
    let provider = app.buttons["phone.discovery.provider"]
    XCTAssertTrue(provider.waitForExistence(timeout: 10))
    XCTAssertTrue([provider.label, provider.value as? String ?? ""].joined().contains("Yahoo Finance"))
    let search = app.textFields["phone.discovery.query"]
    tap(search, in: app)
    search.typeText("Synthetic")
    tap(app.buttons["phone.discovery.search"], in: app)
    XCTAssertTrue(app.staticTexts["Synthetic Yahoo listing"].waitForExistence(timeout: 10))
    tap(provider, in: app)
    tap(app.buttons["Portfolio Performance"], in: app)
    XCTAssertFalse(app.staticTexts["Synthetic Yahoo listing"].exists)
    tap(app.buttons["phone.discovery.search"], in: app)
    XCTAssertTrue(app.staticTexts["Synthetic PP listing"].waitForExistence(timeout: 10))
    tap(app.buttons["phone.discovery.use"], in: app)
    let name = app.textFields["Name"]
    XCTAssertTrue(name.waitForExistence(timeout: 10))
    XCTAssertEqual(name.value as? String, "Synthetic PP listing")
    tap(app.buttons["Quote Source"].firstMatch, in: app)
    let historical = app.buttons["phone.security.historical-provider"]
    XCTAssertTrue(historical.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue([historical.label, historical.value as? String ?? ""].joined().contains("Portfolio Performance"))
    tap(app.buttons["Save"], in: app)
    let saved = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Synthetic PP listing")).firstMatch
    XCTAssertTrue(saved.waitForExistence(timeout: 10))
  }

  @MainActor
  func testManuallyAddedSecurityAndProviderQuotes() {
    continueAfterFailure = false
    let app = launch(marketData: true)
    importExample(app)
    addSyntheticProviderSecurity(app)
    let update = app.buttons["phone.quotes.update"]
    let listing = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Synthetic listing")).firstMatch
    XCTAssertFalse(update.exists)
    tap(listing, in: app)
    XCTAssertFalse(update.exists)
    XCTAssertFalse(app.buttons["Import quotes"].exists)

    openQuoteRefresh(app)
    tap(app.buttons["phone.quotes.scope"], in: app)
    tap(app.buttons["Synthetic listing"], in: app)
    tap(update, in: app)
    tap(app.buttons["Historical and latest quotes"], in: app)
    XCTAssertTrue(update.waitForExistence(timeout: 15))
    tap(app.buttons["phone.tab.securities"], in: app)
    tap(listing, in: app)
    tap(app.buttons["phone.security.quotes"], in: app)
    let quotes = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "123,45")).firstMatch
    let latest = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "101,9")).firstMatch
    XCTAssertTrue(quotes.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(latest.exists)
    app.buttons["Back"].tap()
    tap(app.buttons["phone.security.events"], in: app)
    let refresh = app.buttons["phone.dividends.update"]
    tap(refresh, in: app)
    let dividend = app.descendants(matching: .any).matching(identifier: "phone.dividends.event").firstMatch
    XCTAssertTrue(dividend.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(dividend.label.contains("3,42"), dividend.label)
    tap(refresh, in: app)
    XCTAssertTrue(app.staticTexts["No dividend events changed"].waitForExistence(timeout: 10))
    app.buttons["Back"].tap()
    tap(app.buttons["Edit"], in: app)
    tap(app.buttons["Quote Source"], in: app)
    tap(app.buttons["phone.security.latest-provider"], in: app)
    tap(app.buttons["Manual"], in: app)
    tap(app.buttons["Save"], in: app)
    openQuoteRefresh(app)
    tap(app.buttons["phone.quotes.update"], in: app)
    XCTAssertTrue(app.buttons["Historical quotes"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["Historical and latest quotes"].exists)
  }

  @MainActor
  func testPPIDSignInSignOutAndCancel() {
    continueAfterFailure = false
    let app = launch(ppAccount: true)
    importExample(app)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.settings"], in: app)
    tap(app.buttons["phone.settings.pp-account"], in: app)
    tap(app.buttons["phone.pp.sign-in"], in: app)
    let signedIn = app.staticTexts["Signed in with Portfolio Performance ID"]
    XCTAssertTrue(signedIn.waitForExistence(timeout: 20), app.debugDescription)
    tap(app.buttons["phone.pp.sign-out"], in: app)
    XCTAssertTrue(app.staticTexts["Signed out of the PP quote service"].waitForExistence(timeout: 10))

    tap(app.buttons["phone.pp.sign-in"], in: app)
    tap(app.buttons["phone.pp.cancel"], in: app)
    XCTAssertTrue(app.staticTexts["Sign-in canceled"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(signedIn.exists)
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
    finishNumericField(in: app)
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
      tap(app.buttons["phone.ledger.add-portfolio"], in: app)
      let name = app.textFields["Name"]
      tap(name, in: app)
      name.typeText(portfolioName + "\n")
      tap(app.buttons["Save"], in: app)
    }
    createPortfolio()
    tap(portfolio, in: app)
    tap(app.buttons["phone.ledger.edit-details"], in: app)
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
    finishNumericField(in: app)
    let shares = app.textFields["Shares"]
    tap(shares, in: app)
    shares.typeText("2.5")
    saveBookingAndWait(in: app)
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
    tap(app.buttons["phone.ledger.edit-details"], in: app)
    tap(app.buttons["phone.entity.delete"], in: app)
    tap(app.sheets.buttons["Delete"], in: app)
    XCTAssertTrue(app.staticTexts["Transactions or investment plans use this portfolio."].waitForExistence(timeout: 10))
  }

  @MainActor
  func testPerformanceBenchmarkShowsSharedComparisonChart() {
    continueAfterFailure = false
    let app = launch(reportDate: "2025-06-30")
    importExample(app)
    tap(app.buttons["phone.tab.performance"], in: app)
    let period = app.buttons["phone.performance.period"]
    let chartBeforeMetrics = app.descendants(matching: .any)["chart.wealth.plot"].firstMatch
    let metrics = app.staticTexts["Time-weighted return"]
    XCTAssertTrue(chartBeforeMetrics.waitForExistence(timeout: 15))
    XCTAssertTrue(app.buttons["phone.tab.performance"].isSelected)
    XCTAssertFalse(app.buttons["Back"].exists)
    let profiles = app.buttons["chart.profiles.open"]
    XCTAssertTrue(profiles.isHittable)
    XCTAssertEqual(profiles.label, "Chart Profiles")
    let reportSettings = app.buttons["phone.analysis.settings"]
    XCTAssertFalse(app.buttons["phone.analysis.scope"].exists)
    XCTAssertTrue(reportSettings.exists)
    XCTAssertLessThan(reportSettings.frame.maxY, period.frame.minY)
    XCTAssertLessThan(period.frame.maxY, chartBeforeMetrics.frame.minY)
    XCTAssertLessThan(chartBeforeMetrics.frame.maxY, metrics.frame.minY)
    XCTAssertFalse(app.staticTexts["Tap the chart to inspect a value"].exists)
    chartBeforeMetrics.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.5)).tap()
    XCTAssertTrue(app.descendants(matching: .any)["chart.wealth.detail"].firstMatch.waitForExistence(timeout: 10))
    tap(app.buttons["phone.performance.benchmark"], in: app)
    XCTAssertTrue(app.staticTexts["No Benchmark Selected"].waitForExistence(timeout: 10))
    let picker = app.buttons["phone.benchmark.security"]
    tap(picker, in: app)
    tap(app.buttons["Synthetische Beispielaktie"], in: app)
    let chart = app.descendants(matching: .any).matching(NSPredicate(
      format: "label == %@", "Benchmark and Portfolio Comparison")).firstMatch
    XCTAssertTrue(chart.waitForExistence(timeout: 15), app.debugDescription)
    tap(chart, in: app)
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = "iPhone benchmark chart with synthetic data"
    screenshot.lifetime = .keepAlways
    add(screenshot)
    XCTAssertEqual(picker.value as? String, "Synthetische Beispielaktie")
  }

  @MainActor
  func testGlobalRecordTransactionOpensFromRiskReportAndReturnsOnCancel() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--phone-scene", "risk-return", "-interfaceLanguage", "en"]
    app.launch()
    let title = app.staticTexts["phone.page.title"]
    XCTAssertTrue(title.wait(for: \.label, toEqual: "Risk and Return", timeout: 15))
    let record = app.buttons["phone.record-transaction"]
    tap(record, in: app)
    XCTAssertTrue(title.wait(for: \.label, toEqual: "New transaction", timeout: 10))
    XCTAssertFalse(record.exists)
    let cancel = app.buttons["phone.task.cancel"]
    XCTAssertLessThan(cancel.frame.midX, app.frame.midX)
    tap(cancel, in: app)
    XCTAssertTrue(title.wait(for: \.label, toEqual: "Risk and Return", timeout: 10))
    XCTAssertTrue(record.isHittable)
    tap(app.buttons["Back"], in: app)
    XCTAssertTrue(title.wait(for: \.label, toEqual: "Performance", timeout: 10))
    XCTAssertTrue(record.isHittable)
  }

  @MainActor
  func testRiskReportShowsSharedScatterAndDrawdown() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    tap(app.buttons["phone.tab.performance"], in: app)
    tap(app.buttons["phone.performance.risk"], in: app)
    let chart = app.descendants(matching: .any).matching(NSPredicate(
      format: "label == %@", "Risk and return scatter plot")).firstMatch
    XCTAssertTrue(chart.waitForExistence(timeout: 15), app.debugDescription)
    let drawdown = app.descendants(matching: .any).matching(NSPredicate(
      format: "label BEGINSWITH %@", "Maximum Drawdown")).firstMatch
    XCTAssertTrue(drawdown.exists)
    let settings = app.buttons["phone.risk.chart-settings"]
    tap(settings, in: app)
    tap(app.buttons["Risk Measure"], in: app)
    tap(app.buttons["Semivolatility"], in: app)
    XCTAssertTrue((settings.value as? String)?.contains("Semivolatility") == true)
    XCTAssertTrue(chart.waitForExistence(timeout: 10))
    tap(settings, in: app)
    tap(app.buttons["Benchmark"], in: app)
    tap(app.buttons["Synthetische Beispielaktie"], in: app)
    XCTAssertTrue(chart.waitForExistence(timeout: 15))
    XCTAssertTrue((settings.value as? String)?.contains("Synthetische Beispielaktie") == true)
    tap(settings, in: app)
    tap(app.buttons["Unit Risk Line"], in: app)
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = "iPhone risk and return chart"
    screenshot.lifetime = .keepAlways
    add(screenshot)
  }

  @MainActor
  func testPerformanceBreakdownsOpenIncomeAndSecurityDetails() {
    continueAfterFailure = false
    let app = launch(reportDate: "2025-06-30")
    importExample(app)
    tap(app.buttons["phone.tab.performance"], in: app)
    tap(app.buttons["phone.performance.contributions"], in: app)
    let income = app.descendants(matching: .any).matching(NSPredicate(
      format: "label BEGINSWITH %@ AND label CONTAINS %@", "Gross Income", "12,34")).firstMatch
    XCTAssertTrue(income.waitForExistence(timeout: 15), app.debugDescription)

    app.buttons["Back"].tap()
    tap(app.buttons["phone.performance.income"], in: app)
    let booking = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
      "Dividend", "12,34")).firstMatch
    tap(booking, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Transaction details")
    app.buttons["Back"].tap()
    app.buttons["Back"].tap()

    tap(app.buttons["phone.performance.securities"], in: app)
    let security = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@",
      "Synthetische Beispielaktie")).firstMatch
    tap(security, in: app)
    tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Security Details")).firstMatch, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Synthetische Beispielaktie")
  }

  @MainActor
  func testTradeFiltersAndLinkedBookingsAfterClosingPosition() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    tap(app.buttons["phone.tab.more"], in: app)
    tap(app.buttons["phone.section.trades"], in: app)
    XCTAssertFalse(app.buttons["phone.analysis.settings"].exists)
    tap(app.buttons["phone.trade.period"], in: app)
    tap(app.buttons["Report settings"], in: app)
    let reportScope = app.buttons["phone.report.scope"].firstMatch
    XCTAssertTrue(reportScope.waitForExistence(timeout: 10))
    XCTAssertEqual(reportScope.label, "Entire Portfolio")
    XCTAssertGreaterThan(app.buttons["Done"].frame.midX, app.frame.midX)
    tap(app.buttons["Done"], in: app)
    tap(app.buttons["phone.trade.filters"], in: app)
    let sort = app.buttons["phone.trade.sort"]
    tap(sort, in: app)
    tap(app.buttons["Start date"], in: app)
    XCTAssertEqual(sort.value as? String, "Start date")
    XCTAssertGreaterThan(app.buttons["Done"].frame.midX, app.frame.midX)
    tap(app.buttons["Done"], in: app)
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
    finishNumericField(in: app)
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
  func testPaymentCalendarMatrixCSVAndLinkedBooking() {
    continueAfterFailure = false
    let app = launch(reportDate: "2025-06-30")
    importExample(app)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.payments"], in: app)
    let chart = app.descendants(matching: .any).matching(NSPredicate(
      format: "label == %@", "Payment History")).firstMatch
    XCTAssertTrue(chart.waitForExistence(timeout: 15), app.debugDescription)
    tap(app.buttons["phone.payments.chart-settings"], in: app)
    tap(app.buttons["Cumulative by Year"], in: app)
    let cumulative = app.descendants(matching: .any).matching(NSPredicate(
      format: "label == %@", "Cumulative Payments by Year")).firstMatch
    XCTAssertTrue(cumulative.waitForExistence(timeout: 10))

    tap(app.buttons["Matrix"], in: app)
    let settings = app.buttons["phone.analysis.settings"]
    let period = app.buttons["phone.payments.period"]
    XCTAssertEqual(settings.frame.midY, period.frame.midY, accuracy: 1)
    XCTAssertFalse(app.buttons["phone.analysis.scope"].exists)
    tap(settings, in: app)
    let reportScope = app.buttons["phone.report.scope"].firstMatch
    tap(reportScope, in: app)
    tap(app.buttons["Synthetisches Depot"], in: app)
    XCTAssertTrue(reportScope.wait(for: \.label, toEqual: "Synthetisches Depot", timeout: 10))
    tap(app.buttons["Done"], in: app)
    XCTAssertTrue(app.buttons["Matrix"].isSelected)
    XCTAssertTrue(app.staticTexts["Synthetisches Depot"].firstMatch.exists)
    tap(settings, in: app)
    tap(reportScope, in: app)
    tap(app.buttons["Entire Portfolio"], in: app)
    tap(app.buttons["Done"], in: app)
    tap(app.buttons["Export CSV"], in: app)
    _ = saveExportInLocalFiles(app, prefix: "Cockpit-Payments-Test")
    let saved = app.descendants(matching: .any).matching(identifier: "phone.csv.saved").firstMatch
    XCTAssertTrue(saved.waitForExistence(timeout: 15), app.debugDescription)
    XCTAssertTrue(saved.label.contains("Cockpit-Payments.csv"), saved.label)

    tap(app.buttons["Calendar"], in: app)
    tap(app.buttons["phone.payments.year"], in: app)
    tap(app.buttons["2025"], in: app)
    let cell = app.descendants(matching: .any).matching(NSPredicate(
      format: "label CONTAINS %@", "12,34")).firstMatch
    XCTAssertTrue(cell.waitForExistence(timeout: 10), app.debugDescription)

    tap(app.buttons["Transactions"], in: app)
    let booking = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
      "Dividend", "12,34")).firstMatch
    tap(booking, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Transaction details")
  }

  @MainActor
  func testWatchlistOnlyPPXMLReplacementThroughFiles() throws {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    openTransfer(app)
    tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Export PP XML")).firstMatch, in: app)
    let folder = saveExportInLocalFiles(app, prefix: "Cockpit-Watchlist")
    XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "phone.export.saved").firstMatch
      .waitForExistence(timeout: 12))

    openPortfolioSwitcher(app)
    tap(app.buttons["New portfolio"], in: app)
    let name = app.textFields["Portfolio name"]
    tap(name, in: app)
    name.typeText("Sandbox")
    tap(app.buttons["Create portfolio"], in: app)

    func openWatchlists() {
      tap(app.buttons["phone.tab.more"], in: app)
      tap(app.buttons["phone.section.watchlists"], in: app)
    }
    func review() {
      openTransfer(app)
      tap(app.buttons["phone.import.xml"], in: app)
      pickSavedFile(app, folder: folder, filePrefix: "Cockpit")
      let picker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"].firstMatch
      XCTAssertTrue(picker.waitForNonExistence(timeout: 15), app.debugDescription)
      XCTAssertTrue(app.buttons["phone.xml.apply"].waitForExistence(timeout: 15))
      XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Review PP XML")
    }
    openWatchlists()
    tap(app.buttons["phone.watchlist.new"], in: app)
    let field = app.textFields["Name"]
    tap(field, in: app)
    field.typeText("Ideas\n")
    waitForKeyboardToClose(in: app)
    tap(app.buttons["Save"], in: app)
    let ideas = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Ideas")).firstMatch
    XCTAssertTrue(ideas.waitForExistence(timeout: 10))

    func assertDismissedWithoutReplacement() {
      XCTAssertTrue(app.buttons["phone.xml.apply"].waitForNonExistence(timeout: 10))
      XCTAssertTrue(app.buttons["phone.import.xml"].waitForExistence(timeout: 10))
      XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Import & Export")
      openWatchlists()
      XCTAssertTrue(ideas.waitForExistence(timeout: 10))
    }

    review()
    tap(app.buttons["phone.xml.cancel"], in: app)
    assertDismissedWithoutReplacement()

    review()
    // After Files closes, XCTest can report the visible glass button as
    // non-hittable. Send a real touch to its center in the app's coordinates.
    let back = app.buttons["phone.header.back"]
    XCTAssertTrue(back.waitForExistence(timeout: 10), app.debugDescription)
    let bounds = app.frame
    let frame = back.frame
    XCTAssertTrue(back.isEnabled && !frame.isEmpty && bounds.contains(frame), app.debugDescription)
    let center = CGVector(dx: frame.midX - bounds.minX, dy: frame.midY - bounds.minY)
    app.coordinate(withNormalizedOffset: .zero).withOffset(center).tap()
    assertDismissedWithoutReplacement()

    review()
    tap(app.buttons["phone.xml.apply"], in: app)
    XCTAssertTrue(app.buttons["Overview"].wait(for: \.isSelected, toEqual: true, timeout: 15))
    openWatchlists()
    XCTAssertTrue(app.staticTexts["No watchlists"].waitForExistence(timeout: 10))
    tap(app.buttons["phone.tab.more"], in: app)
    tap(app.buttons["phone.section.settings"], in: app)
    tap(app.buttons["History"], in: app)
    tap(app.buttons["Undo Last Change"], in: app)
    XCTAssertTrue(app.buttons["Redo Change"].wait(for: \.isEnabled, toEqual: true, timeout: 10))
    openWatchlists()
    tap(ideas, in: app)
    XCTAssertTrue(app.staticTexts["No securities assigned yet."].waitForExistence(timeout: 10))
  }

  @MainActor
  func testPPXMLRoundTripThroughFilesAndCancelReplacement() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    addDeposit("73.21", in: app)
    openTransfer(app)
    tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Export PP XML")).firstMatch, in: app)
    let folder = saveExportInLocalFiles(app, prefix: "Cockpit-XML-Test")
    let saved = app.descendants(matching: .any).matching(identifier: "phone.export.saved").firstMatch
    XCTAssertTrue(saved.waitForExistence(timeout: 12), app.debugDescription)
    XCTAssertTrue(saved.label.contains("Cockpit.xml"), saved.label)

    app.buttons["Overview"].tap()
    openPortfolioSwitcher(app)
    tap(app.buttons["New portfolio"], in: app)
    let name = app.textFields["Portfolio name"]
    tap(name, in: app)
    name.typeText("Existing portfolio before XML")
    tap(app.buttons["Create portfolio"], in: app)
    openAccounts(app)
    tap(app.buttons["Add account"], in: app)
    let account = app.textFields["Name"]
    tap(account, in: app)
    account.typeText("Local account before XML")
    XCTAssertEqual(account.value as? String, "Local account before XML")
    account.typeText("\n")
    waitForKeyboardToClose(in: app)
    tap(app.buttons["Save"], in: app)
    openTransfer(app)
    tap(app.buttons["phone.import.xml"], in: app)
    pickSavedFile(app, folder: folder, filePrefix: "Cockpit")
    tap(app.buttons["phone.xml.cancel"], in: app)
    openAccounts(app)
    let localAccount = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Local account before XML")).firstMatch
    XCTAssertTrue(localAccount.waitForExistence(timeout: 10))
    openTransfer(app)

    tap(app.buttons["phone.import.xml"], in: app)
    pickSavedFile(app, folder: folder, filePrefix: "Cockpit")
    tap(app.buttons["phone.xml.apply"], in: app)
    openJournal(app)
    assertJournalAmount("73,21", in: app)
  }

  @MainActor
  func testCurrencyHistoryAndConverterUseDownloadedRates() {
    continueAfterFailure = false
    let app = launch(marketData: true)
    importExample(app)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.currencies"], in: app)
    tap(app.buttons["phone.currency.update"], in: app)
    let pair = app.buttons["phone.currency.pair"]
    tap(pair, in: app)
    tap(app.buttons["EUR / CHF"], in: app)
    let window = app.buttons["phone.currency.window"]
    tap(window, in: app)
    tap(app.buttons["3 months"], in: app)
    XCTAssertTrue(window.label.contains("3 months"))
    let chart = app.descendants(matching: .any).matching(NSPredicate(
      format: "label == %@", "Exchange rate history for EUR / CHF")).firstMatch
    XCTAssertTrue(chart.waitForExistence(timeout: 15), app.debugDescription)

    tap(app.segmentedControls.buttons["Converter"], in: app)
    let result = app.descendants(matching: .any).matching(identifier: "phone.currency.result").firstMatch
    XCTAssertTrue(result.waitForExistence(timeout: 10))
    XCTAssertTrue(result.label.contains("95,00"), result.label)
    tap(app.buttons["Swap currencies"], in: app)
    XCTAssertTrue(result.label.contains("105,26"), result.label)
    let amount = app.textFields["currency.converter.amount"]
    tap(amount, in: app)
    amount.typeText(".1234")
    XCTAssertTrue(app.staticTexts["Enter an amount with up to two decimal places."].waitForExistence(timeout: 10),
      app.debugDescription)
  }

  @MainActor
  func testOverviewChartFollowsHorizontalDragAndAllowsVerticalScrolling() {
    continueAfterFailure = false
    let app = launch(reportDate: "2025-06-30")
    importExample(app)
    let period = app.buttons["phone.overview.period"]
    XCTAssertTrue(period.waitForExistence(timeout: 15))
    XCTAssertEqual(period.value as? String, "1 year")
    XCTAssertFalse(app.buttons["Portfolios"].exists)
    XCTAssertFalse(app.buttons["Entire Portfolio"].exists)

    let plot = app.descendants(matching: .any)["chart.wealth.plot"].firstMatch
    let detail = app.descendants(matching: .any)["chart.wealth.detail"].firstMatch
    XCTAssertTrue(plot.waitForExistence(timeout: 15), app.debugDescription)
    XCTAssertFalse(detail.exists)
    let left = plot.coordinate(withNormalizedOffset: CGVector(dx: 0.20, dy: 0.5))
    let right = plot.coordinate(withNormalizedOffset: CGVector(dx: 0.87, dy: 0.5))
    left.press(forDuration: 0.05, thenDragTo: right)
    XCTAssertTrue(detail.waitForExistence(timeout: 10))
    let late = detail.label
    XCTAssertTrue(late.contains("€"), late)
    right.press(forDuration: 0.05, thenDragTo: left)
    let early = detail.label
    XCTAssertTrue(early.contains("€"), early)
    XCTAssertNotEqual(early, late)

    tap(app.buttons["phone.privacy"], in: app)
    left.press(forDuration: 0.05, thenDragTo: right)
    XCTAssertTrue(detail.waitForExistence(timeout: 10))
    XCTAssertFalse(detail.label.contains("€"), detail.label)
    XCTAssertFalse(detail.label.contains("Tap or drag"), detail.label)

    let previousY = plot.frame.minY
    let lower = plot.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.76))
    let upper = plot.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.12))
    lower.press(forDuration: 0.05, thenDragTo: upper)
    XCTAssertLessThan(plot.frame.minY, previousY - 35, "A vertical drag over the plot should scroll the page.")
  }

  @MainActor
  func testOverviewRemembersReportingPeriodAfterRelaunch() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    let period = app.buttons["phone.overview.period"]
    tap(period, in: app)
    tap(app.buttons["Year to date"], in: app)
    tap(period, in: app)
    tap(app.buttons["Custom period"], in: app)
    XCTAssertTrue(app.datePickers["chart.period.from"].firstMatch.waitForExistence(timeout: 10))
    XCTAssertTrue(app.datePickers["chart.period.to"].firstMatch.exists)
    tap(app.buttons["Cancel"], in: app)
    XCTAssertEqual(period.value as? String, "Year to date")

    let selectedPeriod = app.buttons.matching(NSPredicate(format: "identifier == %@ AND value == %@",
      "phone.overview.period", "Year to date")).firstMatch
    XCTAssertTrue(selectedPeriod.waitForExistence(timeout: 15), app.debugDescription)
    app.terminate()
    app.launch()
    XCTAssertTrue(selectedPeriod.waitForExistence(timeout: 15), app.debugDescription)
  }

  @MainActor
  func testOverviewRanksHoldingsByComparableValueAndRespectsPrivacy() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--phone-scene", "overview-ranked-holdings", "-interfaceLanguage", "en"]
    app.launch()
    let example = app.buttons["phone.holding.11111111-1111-4111-8111-111111111111"]
    let euro = app.buttons["phone.holding.preview-eur-position"]
    let dollar = app.buttons["phone.holding.preview-usd-position"]
    XCTAssertTrue(dollar.waitForExistence(timeout: 15), app.debugDescription)
    // 1,050 USD converts to less than 900 EUR in the public fixture.
    XCTAssertLessThan(example.frame.minY, euro.frame.minY)
    XCTAssertLessThan(euro.frame.minY, dollar.frame.minY)
    let privacy = app.buttons["phone.privacy"]
    tap(privacy, in: app)
    XCTAssertLessThan(euro.frame.minY, example.frame.minY)
    XCTAssertFalse(dollar.label.contains("1.050"), dollar.label)
    tap(privacy, in: app)
  }

  @MainActor
  func testOverviewOpensAllHoldingsAndOffersFirstAccount() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    let all = app.buttons["phone.overview.holdings"]
    XCTAssertTrue(all.waitForExistence(timeout: 15))
    XCTAssertTrue(app.otherElements["Asset Mix"].exists)
    XCTAssertTrue(app.staticTexts["Capital Gain"].exists)
    tap(all, in: app)
    XCTAssertTrue(app.buttons["Overview"].isSelected)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Holdings")
    tap(app.buttons["phone.holding.11111111-1111-4111-8111-111111111111"], in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Position details")
    let shares = app.descendants(matching: .any).matching(NSPredicate(
      format: "label BEGINSWITH %@ AND label CONTAINS %@", "Shares", "8,5")).firstMatch
    XCTAssertTrue(shares.waitForExistence(timeout: 10), app.debugDescription)
    tap(app.buttons["phone.holding.security"], in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Synthetische Beispielaktie")
    XCTAssertTrue(app.buttons["Overview"].isSelected)

    app.buttons["Overview"].tap()
    openPortfolioSwitcher(app)
    tap(app.buttons["New portfolio"], in: app)
    let name = app.textFields["Portfolio name"]
    tap(name, in: app)
    name.typeText("First account test")
    tap(app.buttons["Create portfolio"], in: app)
    tap(app.buttons["phone.overview.first-account"], in: app)
    XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 10))
  }

  @MainActor
  func testAutomaticPurchasePlanRunsOnceWhenReopeningPortfolio() {
    continueAfterFailure = false
    let app = launch()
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
    finishNumericField(in: app)
    selectDuePlanStart(in: app)
    setSwitch(app.switches["phone.plan.automatic"], to: true, in: app)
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
  func testPriceLimitAndProtectedSecurityDeletion() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    app.buttons["Securities"].tap()
    tap(app.buttons["Add security"], in: app)
    let name = app.textFields["Name"]
    tap(name, in: app)
    name.typeText("Mobile limit test\n")
    tap(app.buttons["Price Limits and Reminders"], in: app)
    tap(app.buttons["Define New Attribute"], in: app)
    let attribute = app.textFields["Attribute Name"]
    tap(attribute, in: app)
    attribute.typeText("Trim target\n")
    tap(app.buttons["Add Attribute"], in: app)
    let limit = app.textFields["Price Limit in EUR"]
    // Keep the new field above the keyboard when the attributes card reflows.
    app.scrollViews.firstMatch.swipeUp()
    tap(limit, in: app)
    limit.typeText("180.50")
    finishNumericField(in: app)
    tap(app.buttons["Save"], in: app)

    let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Mobile limit test")).firstMatch
    tap(row, in: app)
    let saved = app.descendants(matching: .any).matching(NSPredicate(
      format: "label BEGINSWITH %@ AND label CONTAINS %@", "Trim target", "180,5")).firstMatch
    XCTAssertTrue(saved.waitForExistence(timeout: 10), app.debugDescription)
    tap(app.buttons["Edit"], in: app)
    tap(app.buttons["phone.entity.delete"], in: app)
    tap(app.sheets.buttons["Delete"], in: app)
    XCTAssertTrue(app.buttons["Add security"].waitForExistence(timeout: 10))
    XCTAssertFalse(row.exists)

    let used = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Synthetische Beispielaktie")).firstMatch
    tap(used, in: app)
    tap(app.buttons["Edit"], in: app)
    tap(app.buttons["phone.entity.delete"], in: app)
    tap(app.sheets.buttons["Delete"], in: app)
    XCTAssertTrue(app.staticTexts["Transactions or investment plans use this security."].waitForExistence(timeout: 10))
  }

  #if DEBUG
  @MainActor
  func testCustomQuoteSourcesRequireManualUpdateAfterOpening() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try PortfolioStore.createNew(directory.appendingPathComponent("Custom.sqlite"))
    let price = Price(date: "2025-06-30", value: "12")
    let security = Security(
      id: "custom", name: "Custom", currency: "EUR", feed: "GENERIC-JSON",
      feedUrl: "https://example.org/{PAGE}",
      feedProperties: ["GENERIC-JSON-DATE": "$[*][0]", "GENERIC-JSON-CLOSE": "$[*][1]"],
      prices: [price])
    try store.save(PortfolioDocument(securities: [security]), name: "Custom")

    var historyCalls = 0
    var latestCalls = 0
    var downloads = QuoteDownloads()
    downloads.today = { price.date }
    downloads.historical = { _, _, _, _ in
      historyCalls += 1
      return QuoteResult(prices: [price], source: "Fixture")
    }
    downloads.latest = { _, _, _ in
      latestCalls += 1
      return LatestQuote(price: price, source: "Fixture")
    }
    let model = PhoneModel(
      directory: directory, sampleURL: nil, reportPreferences: nil, quoteDownloads: downloads)
    defer { model.session.closeDatabase() }
    await model.session.openDatabase(store.url)
    await model.quoteTask?.value

    XCTAssertEqual(historyCalls, 0)
    XCTAssertEqual(latestCalls, 0)
    XCTAssertEqual(model.quoteWarnings.count, 1)

    model.updateQuotes([security], mode: .both)
    await model.quoteTask?.value
    XCTAssertEqual(historyCalls, 1)
    XCTAssertEqual(latestCalls, 1)
  }

  @MainActor
  func testSwitchingPortfoliosDiscardsAnOutstandingQuoteResponse() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let source = try PortfolioStore.createNew(directory.appendingPathComponent("A.sqlite"))
    let destination = try PortfolioStore.createNew(directory.appendingPathComponent("B.sqlite"))
    let price = Price(date: "2025-06-30", value: "12")
    var security = Security(id: "same-security", name: "Holding", currency: "EUR", ticker: "TEST",
      feed: "YAHOO", prices: [price])
    try source.save(PortfolioDocument(securities: [security]), name: "A")
    security.feed = "MANUAL"
    try destination.save(PortfolioDocument(securities: [security]), name: "B")

    var reply: CheckedContinuation<QuoteResult, Never>?
    var downloads = QuoteDownloads()
    downloads.today = { "2025-06-30" }
    downloads.historical = { _, _, _, _ in
      await withCheckedContinuation { reply = $0 }
    }
    downloads.latest = { _, _, _ in nil }
    let model = PhoneModel(directory: directory, sampleURL: nil, reportPreferences: nil, quoteDownloads: downloads)
    defer { model.session.closeDatabase() }
    await model.session.openDatabase(source.url)
    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
    while reply == nil && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
    let pending = try XCTUnwrap(reply)
    let task = try XCTUnwrap(model.quoteTask)
    await model.session.openDatabase(destination.url)
    XCTAssertEqual(model.session.projectName, "B")
    pending.resume(returning: QuoteResult(prices: [Price(date: "2025-06-30", value: "999")],
      warnings: ["Late response from A"], source: "Fixture"))
    await task.value

    XCTAssertEqual(model.document.securities.first?.prices, [price])
    XCTAssertEqual(try destination.snapshot().document.securities.first?.prices, [price])
    XCTAssertNil(model.quoteStatus)
    XCTAssertTrue(model.quoteWarnings.isEmpty)
    XCTAssertNil(model.error)
    XCTAssertFalse(model.quoteUpdating)
  }
  #endif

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
    finishNumericField(in: app)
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
  private func addSyntheticProviderSecurity(_ app: XCUIApplication) {
    tap(app.buttons["phone.tab.securities"], in: app)
    tap(app.buttons["Add security"], in: app)
    let name = app.textFields["Name"]
    tap(name, in: app)
    name.typeText("Synthetic listing\n")
    let ticker = app.textFields["Ticker"]
    tap(ticker, in: app)
    ticker.typeText("TESTX\n")
    let isin = app.textFields["ISIN"]
    tap(isin, in: app)
    isin.typeText("DE000A0X9AA8\n")
    tap(app.buttons["Quote Source"], in: app)
    let provider = app.buttons["phone.security.historical-provider"]
    XCTAssertTrue(provider.label.contains("Yahoo Finance") || provider.value as? String == "Yahoo Finance",
      app.debugDescription)
    tap(app.buttons["Save"], in: app)
    XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Synthetic listing"))
      .firstMatch.waitForExistence(timeout: 10), app.debugDescription)
  }

  @MainActor
  func testHistoricalQuoteCSVRoundTripThroughFiles() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    assertExampleSecurity(app)
    tap(app.buttons["phone.security.quotes"], in: app)
    tap(app.buttons["phone.quotes.add-history"], in: app)
    enterQuote("123.45", in: app)
    let quote = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "123,45")).firstMatch
    XCTAssertTrue(quote.waitForExistence(timeout: 10))
    tap(app.buttons["Export historical quotes as CSV …"], in: app)
    let folder = saveExportInLocalFiles(app, prefix: "Cockpit-Quotes-Test")
    let saved = app.descendants(matching: .any).matching(identifier: "phone.csv.saved").firstMatch
    XCTAssertTrue(saved.waitForExistence(timeout: 10))
    XCTAssertTrue(saved.label.contains("Cockpit-Quotes.csv"))

    tap(quote, in: app)
    tap(app.buttons["phone.quotes.delete"], in: app)
    tap(app.sheets.buttons["Delete"], in: app)
    XCTAssertTrue(quote.waitForNonExistence(timeout: 10))
    XCTAssertFalse(app.buttons["phone.quotes.import"].exists)
    openTransfer(app)
    tap(app.buttons["phone.import.quotes"], in: app)
    tap(app.buttons["phone.import.quote-security"], in: app)
    tap(app.buttons["Synthetische Beispielaktie"], in: app)
    tap(app.buttons["phone.import.choose"], in: app)
    pickSavedFile(app, folder: folder, filePrefix: "Cockpit-Quotes")
    tap(app.buttons["Import quotes"], in: app)
    assertExampleSecurity(app)
    tap(app.buttons["phone.security.quotes"], in: app)
    XCTAssertTrue(quote.waitForExistence(timeout: 10), app.debugDescription)
  }

  @MainActor
  func testNamedCSVTransferAndDuplicateProtection() {
    continueAfterFailure = false
    let app = launch(importFixtures: [
      "COCKPIT_TEST_IMPORT_CSV":
        "Datum;Typ;Betrag;Währung;Konto;Gegenkonto\n2025-06-26;TRANSFER_OUT;19,23;EUR;Synthetisches Konto;Named reserve"
    ])
    importExample(app)
    openAccounts(app)
    tap(app.buttons["Add account"], in: app)
    let name = app.textFields["Name"]
    tap(name, in: app)
    name.typeText("Named reserve")
    tap(app.buttons["Save"], in: app)

    func openCSVPreview() {
      openTransfer(app)
      tap(app.buttons["phone.import.csv"], in: app)
      tap(app.switches["Use account and portfolio names from each CSV row"], in: app)
      tap(app.buttons["phone.import.choose"], in: app)
    }
    openCSVPreview()
    tap(app.buttons["phone.import.commit"], in: app)
    openJournal(app)
    let transfer = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
      "Transfer Out", "19,23")).firstMatch
    tap(transfer, in: app)
    let peer = app.buttons["phone.booking.counterpart"]
    XCTAssertTrue(peer.waitForExistence(timeout: 10))
    XCTAssertTrue(peer.label.contains("Named reserve"))
    tap(peer, in: app)
    XCTAssertTrue(app.staticTexts["Transfer In"].waitForExistence(timeout: 10))

    openCSVPreview()
    let commit = app.buttons["phone.import.commit"]
    XCTAssertTrue(commit.waitForExistence(timeout: 10))
    XCTAssertFalse(commit.isEnabled)
    XCTAssertTrue(app.switches["Include duplicate"].firstMatch.exists)
  }

  @MainActor
  func testLargeSecurityDirectorySearchAndNavigation() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--phone-scene", "test-securities-directory", "-interfaceLanguage", "en"]
    app.launch()
    tap(app.buttons["phone.tab.securities"], in: app)
    let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Synthetic security 1,")).firstMatch
    XCTAssertTrue(first.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(app.buttons["Add DivvyDiary key …"].exists)

    let search = app.textFields["Search securities"]
    tap(search, in: app)
    search.typeText("EX320\n")
    let found = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Synthetic security 320")).firstMatch
    XCTAssertTrue(found.waitForExistence(timeout: 10), app.debugDescription)
    tap(found, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Synthetic security 320")
  }

  @MainActor
  func testInactiveSecurityVisibilityFollowsSettings() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    let list = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Archive list")).firstMatch
    func openWatchlists() {
      tap(app.buttons["phone.tab.more"], in: app)
      tap(app.buttons["phone.section.watchlists"], in: app)
    }
    openWatchlists()
    tap(app.buttons["phone.watchlist.new"], in: app)
    let name = app.textFields["Name"]
    tap(name, in: app)
    name.typeText("Archive list\n")
    tap(app.switches["Synthetische Beispielaktie"], in: app)
    tap(app.buttons["Save"], in: app)
    XCTAssertTrue(list.waitForExistence(timeout: 10))
    assertExampleSecurity(app)
    tap(app.buttons["Edit"], in: app)
    tap(app.switches["Active"], in: app)
    tap(app.buttons["Save"], in: app)
    app.buttons["Securities"].tap()
    let asset = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Synthetische Beispielaktie")).firstMatch
    XCTAssertTrue(app.staticTexts["No securities found"].waitForExistence(timeout: 10))
    XCTAssertFalse(asset.exists)

    openWatchlists()
    tap(list, in: app)
    tap(app.buttons["Edit"], in: app)
    XCTAssertTrue(app.staticTexts["0 selected · 1 hidden"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["No visible securities."].exists)
    tap(app.buttons["Save"], in: app)
    XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 10))

    app.buttons["More"].tap()
    tap(app.buttons["phone.section.settings"], in: app)
    tap(app.switches["Show Inactive Items"], in: app)
    app.buttons["Securities"].tap()
    XCTAssertTrue(asset.waitForExistence(timeout: 10))
    openWatchlists()
    tap(list, in: app)
    tap(app.buttons["Edit"], in: app)
    XCTAssertTrue(app.staticTexts["1 selected"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.switches["Synthetische Beispielaktie (inactive)"].exists)
  }

  @MainActor
  func testAutomaticDeliveryWithdrawalAndInterestPlans() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.plans"], in: app)
    func enter(_ name: String, amount: String) {
      let field = app.textFields["Name"]
      tap(field, in: app)
      field.typeText(name + "\n")
      app.scrollViews.firstMatch.swipeUp()
      setSwitch(app.switches["phone.plan.automatic"], to: true, in: app)
      let input = app.textFields["Amount in account currency"]
      tap(input, in: app)
      input.typeText(amount)
      finishNumericField(in: app)
      selectDuePlanStart(in: app)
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
  func testProviderKeyCanBeStoredAndRemoved() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.settings"], in: app)
    tap(app.buttons["phone.settings.provider-keys"], in: app)
    func selectProvider() {
      tap(app.buttons["phone.keys.provider"], in: app)
      tap(app.buttons["Nasdaq Data Link (Quandl)"], in: app)
    }
    selectProvider()
    XCTAssertTrue(app.staticTexts["No API key saved"].waitForExistence(timeout: 10))
    let key = app.secureTextFields["API key"]
    tap(key, in: app)
    key.typeText("synthetic-only-token")
    tap(app.buttons["Save API key"], in: app)
    XCTAssertTrue(app.staticTexts["API key saved"].waitForExistence(timeout: 10), app.debugDescription)
    app.buttons["Back"].tap()
    tap(app.buttons["phone.settings.provider-keys"], in: app)
    selectProvider()
    XCTAssertTrue(app.staticTexts["API key saved"].waitForExistence(timeout: 10))
    tap(app.buttons["Remove API key"], in: app)
    tap(app.sheets.buttons["Remove API key"], in: app)
    XCTAssertTrue(app.staticTexts["No API key saved"].waitForExistence(timeout: 10))
  }

  @MainActor
  func testBaseCurrencySavesAndPersistsAfterRelaunch() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    let field = app.textFields["Base Currency"]
    let save = app.buttons["Save"]

    func openCurrencySettings() {
      tap(app.buttons["phone.tab.more"], in: app)
      tap(app.buttons["phone.section.settings"], in: app)
      reveal(field, in: app)
    }

    func replaceCurrency(with value: String, deleting length: Int) {
      tap(field, in: app)
      field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: length))
      field.typeText(value)
      XCTAssertEqual((field.value as? String)?.lowercased(), value.lowercased())
      field.typeText("\n")
    }

    openCurrencySettings()
    XCTAssertEqual(field.value as? String, "EUR")
    replaceCurrency(with: "US", deleting: 3)
    tap(save, in: app)
    let validation = app.staticTexts["The currency must consist of three letters."]
    XCTAssertTrue(validation.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(field.value as? String, "US", "The invalid input remains available for correction.")

    replaceCurrency(with: " usd", deleting: 2)
    XCTAssertNotEqual(field.value as? String, "USD", "The draft still needs to be normalized on save.")
    tap(save, in: app)
    let saved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "USD"), object: field)
    XCTAssertEqual(XCTWaiter.wait(for: [saved], timeout: 15), .completed, app.debugDescription)
    XCTAssertFalse(save.isEnabled, "The saved currency can only be submitted again after an edit.")

    app.terminate()
    app.launch()
    openCurrencySettings()
    XCTAssertEqual(field.value as? String, "USD")
    XCTAssertFalse(save.isEnabled)
  }

  @MainActor
  func testSettingsHideValuesPersistsAndCanBeReversedFromOverview() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    func openDisplaySettings() {
      tap(app.buttons["phone.tab.more"], in: app)
      tap(app.buttons["phone.section.settings"], in: app)
    }
    openDisplaySettings()
    let toggle = app.switches["Hide Values"]
    setSwitch(toggle, to: true, in: app)
    reopenPortfolio(app)
    let privacy = app.buttons["phone.privacy"]
    XCTAssertEqual(privacy.label, "Show Values")
    XCTAssertTrue(app.staticTexts["Value hidden"].firstMatch.waitForExistence(timeout: 10))
    tap(privacy, in: app)
    XCTAssertEqual(privacy.label, "Hide Values")
    openDisplaySettings()
    reveal(toggle, in: app)
    XCTAssertEqual(toggle.value as? String, "0")
  }

  @MainActor
  func testPrivacyPolicyMovesToPortfolioReportSettings() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.settings"], in: app)
    let privacy = app.links["phone.settings.privacy-policy"]
    XCTAssertFalse(privacy.exists)
    tap(app.buttons["Report settings"], in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Report settings")
    let basis = app.buttons["phone.report.cost-basis"]
    XCTAssertTrue(basis.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(privacy.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertGreaterThan(privacy.frame.minY, basis.frame.maxY)
    XCTAssertGreaterThan(app.buttons["phone.report.recalculate"].frame.minY, privacy.frame.maxY)
  }

  @MainActor
  func testLanguageSettingAppliesImmediatelyAndPersists() {
    continueAfterFailure = false
    let app = launch()
    XCTAssertTrue(app.buttons["phone.portfolio.example"].waitForExistence(timeout: 15))
    XCTAssertFalse(app.buttons["phone.settings.language"].exists)
    importExample(app)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.settings"], in: app)

    func select(_ option: String, title: String, languageLabel: String, overview: String) {
      let picker = app.buttons["phone.settings.language"]
      tap(picker, in: app)
      tap(app.buttons[option], in: app)
      XCTAssertTrue(app.buttons[overview].waitForExistence(timeout: 10), app.debugDescription)
      XCTAssertEqual(app.staticTexts["phone.page.title"].label, title)
      XCTAssertEqual(picker.label, languageLabel)
      XCTAssertEqual(picker.value as? String, option)
    }

    select("Deutsch", title: "Einstellungen", languageLabel: "Sprache", overview: "Übersicht")
    select("English", title: "Settings", languageLabel: "Language", overview: "Overview")
    select("Deutsch", title: "Einstellungen", languageLabel: "Sprache", overview: "Übersicht")
    app.terminate()
    let session = app.launchArguments[1]
    app.launchArguments = ["--phone-test-session", session, "-AppleLanguages", "(en)"]
    app.launch()
    XCTAssertFalse(app.buttons["phone.settings.language"].exists)
    XCTAssertTrue(app.buttons["Übersicht"].waitForExistence(timeout: 15), app.debugDescription)
    app.buttons["Mehr"].tap()
    tap(app.buttons["phone.section.settings"], in: app)
    select("English", title: "Settings", languageLabel: "Language", overview: "Overview")
  }

  @MainActor
  private func enterQuote(_ value: String, in app: XCUIApplication) {
    let field = app.textFields["Quote in EUR"]
    tap(field, in: app)
    field.typeText(value)
    saveFromFocusedField(in: app)
  }

  @MainActor
  func testSecurityNoteAndStockSplit() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    assertExampleSecurity(app)
    tap(app.buttons["phone.security.events"], in: app)
    tap(app.buttons["Add note"], in: app)
    let textView = app.textViews.firstMatch
    let input = textView.exists ? textView : app.textFields["Note"]
    tap(input, in: app)
    input.typeText("Synthetic research note")
    tap(app.buttons["Save"], in: app)
    let note = app.buttons["phone.security.note.0"]
    tap(note, in: app)
    tap(app.buttons["Delete note …"], in: app)
    app.sheets.buttons["Delete"].tap()
    XCTAssertTrue(app.staticTexts["No events recorded for this security."].waitForExistence(timeout: 10))

    tap(app.buttons["Record stock split"], in: app)
    let new = app.textFields["New number of shares"]
    let old = app.textFields["Old number of shares"]
    tap(new, in: app)
    new.typeText("2")
    finishNumericField(in: app)
    tap(old, in: app)
    old.typeText("1")
    finishNumericField(in: app)
    tap(app.buttons["Check impact"], in: app)
    let counts = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@",
      "Historical quotes to adjust: 2")).firstMatch
    XCTAssertTrue(counts.waitForExistence(timeout: 10))
    tap(app.buttons["Apply split"], in: app)
    app.sheets.buttons["Apply split"].tap()
    let split = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "2:1")).firstMatch
    XCTAssertTrue(split.waitForExistence(timeout: 10))
    app.buttons["Back"].tap()
    tap(app.buttons["phone.security.quotes"], in: app)
    let adjusted = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "62,5625")).firstMatch
    XCTAssertTrue(adjusted.waitForExistence(timeout: 10))
  }

  @MainActor
  func testGermanPrivacy() {
    continueAfterFailure = false
    let app = launch(language: "de")
    importExample(app)
    let privacy = app.buttons["phone.privacy"]
    XCTAssertTrue(privacy.waitForExistence(timeout: 10))
    let unmasked = privacy.label
    privacy.tap()
    XCTAssertNotEqual(privacy.label, unmasked)
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", "Wert ausgeblendet")).firstMatch
      .waitForExistence(timeout: 10))
    privacy.tap()
    XCTAssertEqual(privacy.label, unmasked)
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
  func testMappedCSVImport() {
    continueAfterFailure = false
    let app = launch(importFixtures: [
      "COCKPIT_TEST_IMPORT_CSV": "BookingDay;Kind;Settlement;Währung\n2025-05-07;DEPOSIT;41,73;EUR"
    ], openExample: true)
    XCTAssertTrue(app.buttons["phone.privacy"].waitForExistence(timeout: 15))
    openTransfer(app)
    tap(app.buttons["phone.import.csv"], in: app)
    app.buttons["phone.import.account"].tap()
    app.buttons["Synthetisches Konto · EUR"].tap()
    app.staticTexts["phone.import.columns"].tap()

    for (key, text) in [("date", "BookingDay"), ("type", "Kind"), ("amount", "Settlement")] {
      let field = app.textFields["phone.import.column." + key]
      tap(field, in: app)
      field.typeText(text)
      XCTAssertEqual(field.value as? String, text)
      field.typeText("\n")
      waitForKeyboardToClose(in: app)
    }
    tap(app.buttons["phone.import.choose"], in: app)
    XCTAssertTrue(app.buttons["phone.import.commit"].waitForExistence(timeout: 10))
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Import preview")
    tap(app.buttons["phone.import.commit"], in: app)
    openJournal(app)
    assertJournalAmount("41,73", in: app)
  }

  @MainActor
  func testAccountCSVImportCanCancelFilesAndRetryWithoutDuplicatingTheBooking() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    addDeposit("47.26", in: app)
    let deposits = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
      "Deposit", "47,26"))
    let actions = app.buttons["phone.journal.actions"]
    tap(app.buttons["phone.journal.select"], in: app)
    tap(deposits.firstMatch, in: app)
    tap(actions, in: app)
    tap(app.buttons["Selection as CSV …"], in: app)
    let folder = saveExportInLocalFiles(app, prefix: "Cockpit-Account-Import")
    tap(actions, in: app)
    tap(app.buttons["phone.journal.delete-selection"], in: app)
    tap(app.sheets.buttons["Delete"], in: app)
    XCTAssertTrue(deposits.firstMatch.waitForNonExistence(timeout: 10))

    func chooseAccountCSV() {
      openAccounts(app)
      tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Synthetisches Konto")).firstMatch, in: app)
      tap(app.buttons["Import transactions"], in: app)
      tap(app.buttons["CSV transactions"], in: app)
      let destination = app.buttons["phone.import.account"]
      XCTAssertTrue(destination.label.contains("Synthetisches Konto"))
      XCTAssertFalse(destination.isEnabled)
      tap(app.buttons["phone.import.choose"], in: app)
    }
    chooseAccountCSV()
    cancelFilesPicker(app)
    XCTAssertTrue(app.buttons["phone.import.choose"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["phone.import.commit"].exists)
    tap(app.buttons["Back"], in: app)
    tap(app.buttons["phone.ledger.open-transactions"], in: app)
    XCTAssertTrue(app.buttons["phone.journal.scope"].firstMatch.label.contains("Synthetisches Konto"))
    XCTAssertEqual(deposits.count, 0)

    chooseAccountCSV()
    pickSavedFile(app, folder: folder, filePrefix: "Cockpit-Selected-Transactions")
    tap(app.buttons["phone.import.commit"], in: app)
    tap(app.buttons["Back"], in: app)
    tap(app.buttons["phone.ledger.open-transactions"], in: app)
    XCTAssertTrue(app.buttons["phone.journal.scope"].firstMatch.label.contains("Synthetisches Konto"))
    XCTAssertTrue(deposits.firstMatch.waitForExistence(timeout: 10))
    XCTAssertEqual(deposits.count, 1)
  }

  @MainActor
  func testAccountCSVImportKeepsTheLaunchingAccountLocked() {
    continueAfterFailure = false
    let app = launch(importFixtures: [
      "COCKPIT_TEST_IMPORT_CSV": "Datum;Typ;Betrag;Währung\n2025-05-07;DEPOSIT;24,78;EUR"
    ])
    importExample(app)
    openAccounts(app)
    tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Synthetisches Konto")).firstMatch, in: app)
    tap(app.buttons["Import transactions"], in: app)
    tap(app.buttons["CSV transactions"], in: app)
    let destination = app.buttons["phone.import.account"]
    XCTAssertTrue(destination.waitForExistence(timeout: 10))
    XCTAssertTrue(destination.label.contains("Synthetisches Konto"), destination.label)
    XCTAssertFalse(destination.isEnabled)
    tap(app.buttons["phone.import.choose"], in: app)
    tap(app.buttons["phone.import.commit"], in: app)
    app.buttons["Back"].tap()
    XCTAssertTrue(app.buttons["phone.ledger.open-transactions"].waitForExistence(timeout: 10), app.debugDescription)
    tap(app.buttons["phone.ledger.open-transactions"], in: app)
    XCTAssertTrue(app.buttons["phone.journal.scope"].firstMatch.label.contains("Synthetisches Konto"))
    assertJournalAmount("24,78", in: app)
    tap(app.buttons["Back"], in: app)
    tap(app.buttons["phone.journal.reset-filters"], in: app)
    XCTAssertTrue(app.buttons["phone.journal.scope"].firstMatch.label.contains("All accounts & portfolios"))
    XCTAssertFalse(app.buttons["phone.journal.reset-filters"].exists)
  }

  @MainActor
  func testAccountPDFImportRoutesBothLegsToTheChosenAccounts() {
    continueAfterFailure = false
    let statement = """
      Kontoauszug Nordax Bank AB (publ)
      Gävlegatan 22
      Währung: EUR
      Zeitraum: 01.05.2025 bis 31.05.2025
      Kontostand am 01.05.2025 40,00
      Summe Auszahlungen 28,37
      Summe gebuchter Zinsertrag 0,00
      Summe ausländische Quellensteuer 0,00
      Kontostand am 31.05.2025 11,63
      Valuta Datum Zahlungsvorgang Belastung Gutschrift Saldo
      01.05.2025 Alter Kontostand 40,00
      07.05.2025 Übertrag des verlängerten 28,37 11,63
      Einlagebetrages
      31.05.2025 Neuer Kontostand 11,63
      Einlagensicherung
      Seite 1 von 1
      """
    let pdf = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { context in
      context.beginPage()
      for (row, line) in statement.components(separatedBy: .newlines).enumerated() {
        (line as NSString).draw(at: CGPoint(x: 30, y: 30 + row * 18), withAttributes: [.font: UIFont.systemFont(ofSize: 11)])
      }
    }
    let app = launch(importFixtures: ["COCKPIT_TEST_IMPORT_PDF": pdf.base64EncodedString(),
      "COCKPIT_TEST_INCLUDE_INVALID_PDF": "1"])
    importExample(app)
    openAccounts(app)
    tap(app.buttons["Add account"], in: app)
    let name = app.textFields["Name"]
    tap(name, in: app)
    name.typeText("Statement counterpart\n")
    tap(app.buttons["Save"], in: app)
    tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Synthetisches Konto")).firstMatch, in: app)
    tap(app.buttons["Import transactions"], in: app)
    tap(app.buttons["PDF statements"], in: app)
    let destination = app.buttons["phone.import.account"]
    XCTAssertTrue(destination.waitForExistence(timeout: 10))
    XCTAssertFalse(destination.isEnabled)
    tap(app.buttons["phone.import.pdf-counterpart"], in: app)
    tap(app.buttons["Statement counterpart · EUR"], in: app)
    tap(app.buttons["phone.import.choose"], in: app)
    let commit = app.buttons["phone.import.commit"]
    XCTAssertTrue(commit.waitForExistence(timeout: 15), app.debugDescription)
    XCTAssertFalse(commit.isEnabled)
    XCTAssertTrue(commit.isHittable)
    XCTAssertTrue(app.buttons["phone.task.cancel"].exists)
    XCTAssertFalse(app.buttons["phone.tab.more"].exists)
    tap(app.buttons["Deselect files with errors"], in: app)
    XCTAssertTrue(commit.isEnabled, app.debugDescription)
    XCTAssertTrue(commit.isHittable)
    XCTAssertTrue(app.descendants(matching: .any)["phone.import.destinations"].firstMatch.exists)
    tap(commit, in: app)
    app.buttons["Back"].tap()
    tap(app.buttons["phone.ledger.open-transactions"], in: app)
    assertJournalAmount("28,37", in: app)
    let linked = app.buttons["phone.booking.counterpart"]
    XCTAssertTrue(linked.waitForExistence(timeout: 10))
    XCTAssertTrue(linked.label.contains("Statement counterpart"), linked.label)
    tap(linked, in: app)
    XCTAssertTrue(app.staticTexts["Transfer In"].waitForExistence(timeout: 10), app.debugDescription)
  }

  @MainActor
  func testFlexMapsEachSourceAccount() {
    continueAfterFailure = false
    let app = launch(importFixtures: [
      "COCKPIT_TEST_IMPORT_FLEX": """
        <FlexQueryResponse><FlexStatements count="2">
          <FlexStatement accountId="TEST-A">
            <CashTransactions>
              <CashTransaction currency="EUR" dateTime="20250101" amount="27.15" type="Deposits &amp; Withdrawals"/>
            </CashTransactions>
          </FlexStatement>
          <FlexStatement accountId="TEST-B">
            <CashTransactions>
              <CashTransaction currency="EUR" dateTime="20250101" amount="37.25" type="Deposits &amp; Withdrawals"/>
            </CashTransactions>
          </FlexStatement>
        </FlexStatements></FlexQueryResponse>
        """
    ])
    importExample(app)
    app.buttons["More"].tap()
    app.buttons["phone.section.accounts"].tap()
    app.buttons["Add account"].tap()
    let name = app.textFields["Name"]
    XCTAssertTrue(name.waitForExistence(timeout: 10))
    name.tap()
    name.typeText("Second test account")
    tap(app.buttons["Save"], in: app)

    openTransfer(app)
    tap(app.buttons["phone.import.flex"], in: app)
    app.buttons["phone.flex.choose"].tap()

    tap(app.buttons["phone.flex.TEST-A.EUR"], in: app)
    app.buttons["Synthetisches Konto · EUR"].tap()
    tap(app.buttons["phone.flex.TEST-B.EUR"], in: app)
    app.buttons["Synthetisches Konto · EUR"].tap()
    XCTAssertFalse(app.buttons["phone.flex.preview"].isEnabled)
    tap(app.buttons["phone.flex.TEST-B.EUR"], in: app)
    app.buttons["Second test account · EUR"].tap()
    tap(app.buttons["phone.flex.preview"], in: app)
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Second test account"))
      .firstMatch.waitForExistence(timeout: 10))
    tap(app.buttons["phone.import.commit"], in: app)
    openJournal(app)
    assertJournalAmount("37,25", in: app)
    let title = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Second test account")).firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 10))
  }

  @MainActor
  func testAllocationKeepsDistributionAndClassificationActionsReachable() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--phone-scene", "allocation-classifications",
                           "-interfaceLanguage", "en", "-AppleLanguages", "(en)"]
    app.launch()

    let picker = app.buttons["phone.allocation.classification"]
    let actual = app.buttons["Actual"]
    let target = app.buttons["Target"]
    let edit = app.buttons["Edit Classification"]
    XCTAssertTrue(actual.waitForExistence(timeout: 10))
    XCTAssertTrue(actual.isSelected)
    XCTAssertLessThan(picker.frame.minY, actual.frame.minY)
    XCTAssertLessThan(actual.frame.maxY, edit.frame.minY)
    tap(target, in: app)
    XCTAssertTrue(target.isSelected)
    XCTAssertTrue(app.staticTexts["Desired Distribution"].firstMatch.waitForExistence(timeout: 10))
    tap(actual, in: app)
    XCTAssertTrue(actual.isSelected)

    tap(app.buttons["Categories and Assignments"], in: app)
    let assignment = app.staticTexts["Synthetische Beispielaktie"]
    reveal(assignment.firstMatch, in: app)
    XCTAssertTrue(assignment.firstMatch.exists)

    tap(edit, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Edit Classification")
    XCTAssertTrue(app.textFields["Classification Name"].exists)
  }

  @MainActor
  func testClassificationAndRebalancing() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.allocation"], in: app)
    let scope = app.buttons["phone.allocation.scope"]
    XCTAssertTrue(scope.waitForExistence(timeout: 10))
    let originalScope = scope.label
    tap(scope, in: app)
    let cancel = app.buttons["Cancel"]
    XCTAssertTrue(cancel.waitForExistence(timeout: 10))
    XCTAssertLessThan(cancel.frame.midX, app.frame.midX)
    tap(cancel, in: app)
    XCTAssertTrue(cancel.waitForNonExistence(timeout: 10))
    XCTAssertEqual(scope.label, originalScope)
    tap(scope, in: app)
    let search = app.textFields["phone.scope.search"]
    tap(search, in: app)
    search.typeText("Konto")
    XCTAssertFalse(app.buttons["Synthetisches Depot"].exists)
    // The keyboard expands the sheet after the search result becomes hittable.
    tapSettledRow(app.buttons["Synthetisches Konto"], in: app)
    XCTAssertTrue(search.waitForNonExistence(timeout: 10))
    XCTAssertTrue(scope.label.contains("Synthetisches Konto"))
    tap(scope, in: app)
    tap(app.buttons["Entire Portfolio"], in: app)
    app.buttons["Classifications"].tap()
    tap(app.buttons["New Classification"], in: app)
    let taxonomy = app.textFields["Classification Name"]
    tap(taxonomy, in: app)
    taxonomy.typeText("Equity target\n")

    tap(app.buttons["phone.taxonomy.addMainCategory"], in: app)
    app.scrollViews.firstMatch.swipeDown()
    let target = app.textFields["Target Weight in %"]
    tap(target, in: app)
    target.typeText(XCUIKeyboardKey.delete.rawValue + "70")
    tap(app.buttons["phone.field.done"], in: app)

    app.scrollViews.firstMatch.swipeUp()
    tap(app.buttons["phone.taxonomy.add-assignments"], in: app)
    selectTaxonomyAsset("Synthetische Beispielaktie", in: app)
    XCTAssertTrue(app.textFields["Weight for Synthetische Beispielaktie in percent"].exists)

    for _ in 0..<3 { app.scrollViews.firstMatch.swipeDown() }
    tap(app.buttons["phone.taxonomy.addMainCategory"], in: app)
    app.scrollViews.firstMatch.swipeDown()
    tap(target, in: app)
    target.typeText(XCUIKeyboardKey.delete.rawValue + "30")
    tap(app.buttons["phone.field.done"], in: app)
    app.scrollViews.firstMatch.swipeUp()
    tap(app.buttons["phone.taxonomy.add-assignments"], in: app)
    selectTaxonomyAsset("Synthetisches Konto", in: app)
    XCTAssertTrue(app.textFields["Weight for Synthetisches Konto in percent"].exists)
    tap(app.buttons["Save"], in: app)
    let actual = app.buttons["Actual"]
    let desired = app.buttons["Target"]
    XCTAssertTrue(actual.waitForExistence(timeout: 10))
    XCTAssertTrue(actual.isSelected)
    tap(desired, in: app)
    let targetChart = app.descendants(matching: .any).matching(NSPredicate(
      format: "label == %@", "Desired Distribution")).firstMatch
    XCTAssertTrue(targetChart.waitForExistence(timeout: 15))

    tap(app.buttons["Rebalancing"], in: app)
    tap(app.buttons["Calculate"], in: app)
    XCTAssertTrue(app.staticTexts["Proposed changes"].waitForExistence(timeout: 15))

    app.scrollViews.firstMatch.swipeDown()
    tap(app.buttons["phone.rebalance.method"], in: app)
    tap(app.buttons["Simple Assignment"], in: app)
    tap(app.buttons["2 of 2 assets included"], in: app)
    let includeAccount = app.switches["Synthetisches Konto"]
    reveal(includeAccount, in: app)
    includeAccount.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    XCTAssertTrue(app.buttons["1 of 2 assets included"].waitForExistence(timeout: 10), app.debugDescription)
    tap(app.buttons["phone.rebalance.cash-flow"], in: app)
    tap(app.buttons["Investment Amount"], in: app)
    let amount = app.textFields["Amount"]
    tap(amount, in: app)
    amount.typeText("20")
    tap(app.buttons["phone.field.done"], in: app)
    tap(app.buttons["Calculate"], in: app)
    XCTAssertTrue(app.staticTexts["Proposed changes"].waitForExistence(timeout: 15), app.debugDescription)

    app.scrollViews.firstMatch.swipeDown()
    tap(app.buttons["phone.rebalance.cash-flow"], in: app)
    tap(app.buttons["Withdrawal"], in: app)
    let proposal = app.staticTexts["Proposed changes"]
    XCTAssertTrue(proposal.waitForNonExistence(timeout: 10),
      "Changing the cash flow must clear the previous rebalancing proposal.")
    tap(app.buttons["Calculate"], in: app)
    XCTAssertTrue(proposal.waitForExistence(timeout: 15), app.debugDescription)

    app.buttons["Back"].tap()
    tap(app.buttons["Edit Classification"], in: app)
    tap(taxonomy, in: app)
    taxonomy.typeText(" adjusted\n")
    tap(app.buttons["Save"], in: app)
    let renamed = app.buttons.matching(NSPredicate(format: "identifier == %@ AND value == %@",
      "phone.allocation.classification", "Equity target adjusted")).firstMatch
    XCTAssertTrue(renamed.waitForExistence(timeout: 10))
    tap(app.buttons["Edit Classification"], in: app)
    tap(app.buttons["Delete Classification"], in: app)
    tap(app.sheets.buttons["Delete Classification"], in: app)
    XCTAssertTrue(app.buttons["New Classification"].waitForExistence(timeout: 10))
    XCTAssertFalse(renamed.exists)
  }

  @MainActor
  func testDashboardUsesSavedChartProfileAndLayout() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.dashboards"], in: app)
    XCTAssertFalse(app.buttons["chart.profiles.open"].exists)
    tap(app.buttons["Add Dashboard"], in: app)
    let dashboard = app.textFields["Name"]
    tap(dashboard, in: app)
    dashboard.typeText("Mobile dashboard\n")
    tap(app.buttons["phone.dashboard.widget.0.0"], in: app)
    XCTAssertTrue(app.staticTexts["General"].exists)
    XCTAssertTrue(app.staticTexts["Chart Profile"].exists)
    tap(app.buttons["chart.profiles.open"], in: app)
    tap(app.buttons["New Profile"], in: app)
    XCTAssertTrue(app.staticTexts["Preview"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.buttons["phone.dashboard.profile.cancel"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.buttons["phone.dashboard.profile.cancel"].isHittable)
    let profile = app.textFields["Profile Name"]
    tap(profile, in: app)
    profile.typeText(" Mobile")
    let profileName = profile.value as? String ?? ""
    XCTAssertTrue(profileName.contains("Mobile"))
    profile.typeText("\n")
    waitForKeyboardToClose(in: app)
    let saveProfile = app.buttons["phone.profiles.save"]
    let seriesActions = app.buttons["Actions for Net Inflows"]
    let series = app.scrollViews.containing(.staticText, identifier: "Chart Series").firstMatch
    XCTAssertTrue(series.waitForExistence(timeout: 10))
    for _ in 0..<4 {
      if seriesActions.isHittable && seriesActions.frame.midY < saveProfile.frame.minY { break }
      series.swipeUp()
    }
    XCTAssertLessThan(seriesActions.frame.midY, saveProfile.frame.minY)
    tap(seriesActions, in: app)
    tap(app.buttons["Move series up"], in: app)
    XCTAssertLessThan(app.staticTexts["Net Inflows"].frame.midY, app.staticTexts["Total Assets"].frame.midY)
    XCTAssertTrue(saveProfile.isHittable)
    tap(saveProfile, in: app)

    let label = app.textFields["dashboard.widget.label"]
    XCTAssertTrue(label.waitForExistence(timeout: 10), app.debugDescription)
    tap(label, in: app)
    label.typeText("Configured value chart")
    XCTAssertEqual(label.value as? String, "Configured value chart")
    label.typeText("\n")
    waitForKeyboardToClose(in: app)
    let picker = app.buttons["chart.profile.picker"].firstMatch
    tap(picker, in: app)
    app.buttons[profileName].tap()
    let widgetPreview = app.buttons["phone.dashboard.widget.preview"]
    tap(widgetPreview, in: app)
    XCTAssertTrue(widgetPreview.isSelected)
    XCTAssertTrue(app.staticTexts["Configured value chart"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
    tap(app.buttons["Done"], in: app)
    XCTAssertEqual(dashboard.value as? String, "Mobile dashboard")

    tap(app.buttons["Add Column"], in: app)
    app.scrollViews.firstMatch.swipeDown()
    tap(app.buttons["phone.dashboard.widget.menu.0.0"], in: app)
    app.buttons["To End of Column 2"].tap()
    XCTAssertTrue(app.buttons["phone.dashboard.widget.1.0"].exists)
    XCTAssertTrue(app.buttons["phone.dashboard.save"].isHittable)
    tap(app.buttons["phone.dashboard.save"], in: app)
    XCTAssertTrue(app.staticTexts["Configured value chart"].waitForExistence(timeout: 15))
    XCTAssertEqual(app.buttons["phone.dashboard.selection"].value as? String, "Mobile dashboard")
    XCTAssertFalse(app.buttons["phone.analysis.scope"].exists)
    tap(app.buttons["phone.analysis.settings"], in: app)
    let reportScope = app.buttons["phone.report.scope"].firstMatch
    XCTAssertTrue(reportScope.waitForExistence(timeout: 10))
    XCTAssertEqual(reportScope.label, "Entire Portfolio")
    tap(app.buttons["Done"], in: app)
    tap(app.buttons["phone.dashboard.actions"], in: app)
    tap(app.buttons["Edit Dashboard"], in: app)
    XCTAssertFalse(app.buttons["phone.dashboard.widget.0.0"].exists)
    tap(app.buttons["phone.dashboard.widget.1.0"], in: app)
    XCTAssertEqual(app.textFields["dashboard.widget.label"].value as? String, "Configured value chart")
    XCTAssertTrue(app.buttons["chart.profile.picker"].firstMatch.waitForExistence(timeout: 10))
    let selection = [picker.label, picker.value as? String ?? ""].joined(separator: " ")
    XCTAssertTrue(selection.contains(profileName), selection)
    XCTAssertFalse(selection.contains("Automatic"), selection)
    tap(app.buttons["phone.dashboard.widget.remove"], in: app)
    tap(app.sheets.buttons["phone.dashboard.widget.confirm-remove"].firstMatch, in: app)
    XCTAssertTrue(app.buttons["phone.dashboard.save"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["phone.dashboard.widget.1.0"].exists)
    tap(app.buttons["Cancel"], in: app)
    XCTAssertTrue(app.staticTexts["Configured value chart"].waitForExistence(timeout: 10))
  }

  @MainActor
  func testLedgerReportsAndJournalKeepTheirOwnScope() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    tap(app.buttons["phone.tab.performance"], in: app)
    tap(app.buttons["phone.analysis.settings"], in: app)
    let basis = app.buttons["phone.report.cost-basis"]
    tap(basis, in: app)
    tap(app.buttons["Moving average"], in: app)
    XCTAssertEqual(basis.value as? String, "Moving average")
    tap(basis, in: app)
    tap(app.buttons["FIFO"], in: app)
    let scope = app.buttons["phone.report.scope"].firstMatch
    tap(scope, in: app)
    app.buttons["Synthetisches Konto"].tap()
    XCTAssertTrue(scope.label.contains("Synthetisches Konto"))
    tap(app.buttons["phone.report.recalculate"], in: app)
    tap(app.buttons["Back"], in: app)
    XCTAssertTrue(app.staticTexts["Synthetisches Konto"].waitForExistence(timeout: 10))
    tap(app.buttons["Overview"], in: app)
    XCTAssertTrue(app.staticTexts["Capital Gain"].waitForExistence(timeout: 15))
    XCTAssertTrue(app.buttons["phone.holding.11111111-1111-4111-8111-111111111111"].waitForExistence(timeout: 15))

    openAccounts(app)
    let portfolio = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Synthetisches Depot")).firstMatch
    tap(portfolio, in: app)
    let value = app.descendants(matching: .any).matching(identifier: "phone.ledger.portfolio-value").firstMatch
    XCTAssertTrue(value.waitForExistence(timeout: 10))
    XCTAssertTrue(value.label.contains("1.063,56"), value.label)
    tap(app.buttons["phone.ledger.record-transaction"], in: app)
    let depotOwner = app.buttons["phone.booking.owner"].firstMatch
    XCTAssertTrue(depotOwner.waitForExistence(timeout: 10))
    XCTAssertTrue(accessibilityText(depotOwner).contains("Synthetisches Depot"), accessibilityText(depotOwner))
    tap(app.buttons["phone.task.cancel"], in: app)
    tap(app.buttons["phone.ledger.open-transactions"], in: app)
    let depotScope = app.buttons["phone.journal.scope"].firstMatch
    XCTAssertTrue(depotScope.waitForExistence(timeout: 10))
    XCTAssertTrue(depotScope.label.contains("Synthetisches Depot"), depotScope.label)
    tap(app.buttons["Back"], in: app)
    let position = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Synthetische Beispielaktie")).firstMatch
    tap(position, in: app)
    XCTAssertTrue(app.staticTexts["Cost Basis"].firstMatch.waitForExistence(timeout: 10))
    let reference = app.buttons["phone.ledger.reference-account"]
    tap(reference, in: app)
    let balance = app.descendants(matching: .any).matching(identifier: "phone.ledger.balance").firstMatch
    XCTAssertTrue(balance.waitForExistence(timeout: 10))
    XCTAssertTrue(balance.label.contains("306,12"), balance.label)
    XCTAssertTrue(app.staticTexts["Balance History"].firstMatch.waitForExistence(timeout: 10))
    XCTAssertTrue(app.buttons["phone.ledger.period"].exists)

    tap(app.buttons["phone.ledger.record-transaction"], in: app)
    let contextualOwner = app.buttons["phone.booking.owner"].firstMatch
    XCTAssertTrue(contextualOwner.waitForExistence(timeout: 10))
    XCTAssertTrue(accessibilityText(contextualOwner).contains("Synthetisches Konto"), accessibilityText(contextualOwner))
    tap(app.buttons["phone.task.cancel"], in: app)

    tap(app.buttons["phone.ledger.open-transactions"], in: app)
    let accountScope = app.buttons["phone.journal.scope"].firstMatch
    XCTAssertTrue(accountScope.waitForExistence(timeout: 10))
    XCTAssertTrue(accountScope.label.contains("Synthetisches Konto"), accountScope.label)
    tap(app.buttons["phone.booking.new"], in: app)
    let bookingOwner = app.buttons["phone.booking.owner"].firstMatch
    XCTAssertTrue(bookingOwner.waitForExistence(timeout: 10))
    XCTAssertTrue(accessibilityText(bookingOwner).contains("Synthetisches Konto"), accessibilityText(bookingOwner))
  }

  @MainActor
  func testLedgerAccountCanBeEditedAndDeletedOnlyWhenUnused() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    openAccounts(app)
    tap(app.buttons["Add account"], in: app)
    let name = app.textFields["Name"]
    tap(name, in: app)
    name.typeText("Temporary savings")
    let note = app.textFields["Note"]
    tap(note, in: app)
    note.typeText("Isolated test note")
    tap(app.buttons["Save"], in: app)

    let newAccount = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Temporary savings")).firstMatch
    tap(newAccount, in: app)
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Isolated test note"))
      .firstMatch.waitForExistence(timeout: 10))
    tap(app.buttons["phone.ledger.edit-details"], in: app)
    tap(name, in: app)
    name.typeText(" updated")
    saveFromFocusedField(in: app)
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Temporary savings updated"))
      .firstMatch.waitForExistence(timeout: 10))
    tap(app.buttons["phone.ledger.edit-details"], in: app)
    tap(app.buttons["phone.entity.delete"], in: app)
    app.sheets.buttons["Delete"].tap()
    XCTAssertTrue(app.buttons["Add account"].waitForExistence(timeout: 10),
      app.staticTexts["phone.page.title"].label)
    XCTAssertFalse(newAccount.exists)

    let usedAccount = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Synthetisches Konto")).firstMatch
    tap(usedAccount, in: app)
    tap(app.buttons["phone.ledger.edit-details"], in: app)
    XCTAssertFalse(app.textFields["Currency"].isEnabled)
    tap(app.buttons["phone.entity.delete"], in: app)
    app.sheets.buttons["Delete"].tap()
    XCTAssertTrue(app.staticTexts["Transactions, portfolios or investment plans use this account."]
      .waitForExistence(timeout: 10))
    XCTAssertTrue(name.exists)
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
    tap(app.buttons["phone.field.done"], in: app)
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
  func testInvestmentPlanGeneratesLinkedBookingAndKeepsItOnDeletion() {
    continueAfterFailure = false
    let app = launch()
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
    finishNumericField(in: app)
    selectDuePlanStart(in: app)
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

  @MainActor
  func testSinglePlanMonthCanBeCancelledBookedAndReopened() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    tap(app.buttons["phone.tab.more"], in: app)
    tap(app.buttons["phone.section.plans"], in: app)
    tap(app.buttons["Add Investment Plan"], in: app)
    let name = app.textFields["Name"]
    tap(name, in: app)
    name.typeText("Single month reserve\n")
    tap(app.buttons["phone.plan.type"].firstMatch, in: app)
    tap(app.buttons["Deposit"], in: app)
    tap(app.buttons["phone.plan.account"].firstMatch, in: app)
    tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Synthetisches Konto")).firstMatch, in: app)
    let amount = app.textFields["Amount in account currency"]
    tap(amount, in: app)
    amount.typeText("43")
    tap(app.buttons["phone.field.done"], in: app)
    tap(app.buttons["Save"], in: app)
    let plan = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Single month reserve")).firstMatch
    tap(plan, in: app)
    tap(app.buttons["phone.plan.book-month"], in: app)
    let month = app.buttons["phone.plan.month"].firstMatch
    XCTAssertTrue(month.waitForExistence(timeout: 10))
    let initialMonth = month.label
    XCTAssertTrue(app.buttons["phone.plan.save-month"].isEnabled)
    tap(app.buttons["Cancel"], in: app)
    XCTAssertTrue(month.waitForNonExistence(timeout: 10))
    tap(app.buttons["phone.plan.book-month"], in: app)
    XCTAssertTrue(month.waitForExistence(timeout: 10))
    XCTAssertEqual(month.label, initialMonth, "Cancelling must leave the selected month open")
    tap(app.buttons["phone.plan.save-month"], in: app)
    XCTAssertTrue(month.waitForNonExistence(timeout: 15))
    tap(app.buttons["phone.plan.book-month"], in: app)
    XCTAssertTrue(month.waitForExistence(timeout: 10))
    XCTAssertNotEqual(month.label, initialMonth, "Saving advances the first open month")
    tap(month, in: app)
    let bookedMonth = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "· booked")).firstMatch
    XCTAssertTrue(bookedMonth.waitForExistence(timeout: 10))
    XCTAssertFalse(bookedMonth.isEnabled, "The completed month must not be bookable twice")
  }

  @MainActor
  private func reopenPortfolio(_ app: XCUIApplication) {
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["phone.privacy"].waitForExistence(timeout: 15))
  }

  @MainActor
  private func openAccounts(_ app: XCUIApplication) {
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.accounts"], in: app)
  }

  @MainActor
  private func openPortfolioSwitcher(_ app: XCUIApplication) {
    tap(app.buttons["phone.tab.more"], in: app)
    tap(app.buttons["phone.manage.switch-portfolio"], in: app)
  }

  @MainActor
  private func openQuoteRefresh(_ app: XCUIApplication) {
    tap(app.buttons["More"], in: app)
    tap(app.buttons["phone.section.settings"], in: app)
    tap(app.buttons["phone.settings.quote-refresh"], in: app)
  }

  @MainActor
  private func openTransfer(_ app: XCUIApplication) {
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.transfer"], in: app)
  }

  @MainActor
  private func tap(_ element: XCUIElement, in app: XCUIApplication) {
    reveal(element, in: app)
    element.tap()
  }

  @MainActor
  private func tapSettledRow(_ element: XCUIElement, in app: XCUIApplication) {
    reveal(element, in: app)
    var position = element.frame
    var since = ContinuousClock.now
    let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
      let frame = element.frame
      if frame != position || !element.isHittable {
        position = frame
        since = .now
        return false
      }
      return since.duration(to: .now) >= .milliseconds(500)
    }, object: nil)
    XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 5), .completed)
    element.tap()
  }

  @MainActor
  private func saveFromFocusedField(in app: XCUIApplication,
                                    file: StaticString = #filePath, line: UInt = #line) {
    let save = app.buttons["Save"]
    reveal(save, in: app)
    let clock = ContinuousClock()
    let started = clock.now
    save.tap()
    // XCTest returns from a tap even when its 60-second animation wait expires.
    XCTAssertLessThan(started.duration(to: clock.now), .seconds(60),
      "Saving from the focused field stalled during the UI transition.", file: file, line: line)
  }

  @MainActor
  private func dismissEditorKeyboard(in app: XCUIApplication) {
    let window = app.frame
    guard let keyboardFrame = visibleKeyboardFrame(in: app) else { return }
    // Start inside the visible scroll view: its frame may reach behind the
    // keyboard, and a fixed editor footer may sit just above the keyboard.
    let scroll = app.scrollViews.firstMatch.frame
    let origin = app.coordinate(withNormalizedOffset: .zero)
    let edge = keyboardFrame.minY - window.minY
    let x = scroll.minX + scroll.width * 0.75 - window.minX
    let y = min(scroll.maxY - window.minY, edge) - 24
    let start = origin.withOffset(CGVector(dx: x, dy: y))
    let end = origin.withOffset(CGVector(dx: x, dy: min(edge + 160, window.height - 20)))
    start.press(forDuration: 0.05, thenDragTo: end)
    waitForKeyboardToClose(in: app)
  }

  @MainActor
  private func finishNumericField(in app: XCUIApplication) {
    tap(app.buttons["phone.field.done"], in: app)
    waitForKeyboardToClose(in: app)
  }

  @MainActor
  private func visibleKeyboardFrame(in app: XCUIApplication) -> CGRect? {
    let window = app.frame
    return app.keyboards.allElementsBoundByIndex.lazy.map(\.frame).first {
      !$0.intersection(window).isEmpty
    }
  }

  @MainActor
  private func waitForKeyboardToClose(in app: XCUIApplication) {
    // iOS can retain the keyboard in the accessibility tree after moving it offscreen.
    let hidden = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
      self.visibleKeyboardFrame(in: app) == nil
    }, object: nil)
    XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 5), .completed,
      "The editor keyboard still covers part of the window.")
  }

  @MainActor
  private func saveBookingAndWait(in app: XCUIApplication) {
    finishNumericField(in: app)
    let save = app.buttons["phone.booking.save"]
    tap(save, in: app)
    XCTAssertTrue(save.waitForNonExistence(timeout: 15), "The booking editor did not close after saving")
  }

  @MainActor
  private func selectTaxonomyAsset(_ name: String, in app: XCUIApplication) {
    let search = app.textFields["Search"].firstMatch
    tap(search, in: app)
    search.typeText(name + "\n")
    dismissEditorKeyboard(in: app)
    let asset = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    XCTAssertTrue(asset.waitForExistence(timeout: 10), "No taxonomy search result for \(name)")
    let scroll = app.scrollViews.firstMatch
    let label = CGVector(dx: 0.25, dy: 0.5)
    for _ in 0..<6 {
      if asset.isHittable {
        asset.tap()
        return
      }
      let row = asset.frame
      let viewport = scroll.frame.intersection(app.frame)
      let point = CGPoint(x: row.minX + row.width * label.dx, y: row.midY)
      if !row.isEmpty && viewport.contains(point) {
        // A nested SwiftUI disclosure can report a visible result as not hittable.
        asset.coordinate(withNormalizedOffset: label).tap()
        return
      }
      if point.y < viewport.minY { scroll.swipeDown() }
      else { scroll.swipeUp() }
    }
    XCTFail("Taxonomy result \(name) is outside the visible form: \(asset.frame); form: \(scroll.frame)")
  }

  @MainActor
  private func selectDuePlanStart(in app: XCUIApplication) {
    // Midway through the previous month leaves time for weekend and holiday adjustments.
    let start = app.datePickers.firstMatch.buttons["Date Picker"]
    tap(start, in: app)
    let previousMonth = app.buttons["DatePicker.PreviousMonth"]
    XCTAssertTrue(previousMonth.waitForExistence(timeout: 10), app.debugDescription)
    previousMonth.tap()
    let day = app.buttons.matching(NSPredicate(format: "label MATCHES %@", ".*\\b15\\b.*")).firstMatch
    XCTAssertTrue(day.waitForExistence(timeout: 10), app.debugDescription)
    day.tap()
    if previousMonth.exists {
      // The compact calendar can stay open after selection. Tap above it to return to the form.
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
    }
    XCTAssertTrue(previousMonth.waitForNonExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(start.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue((start.value as? String ?? "").hasPrefix("15 "), start.debugDescription)
  }

  @MainActor
  private func setSwitch(_ element: XCUIElement, to enabled: Bool, in app: XCUIApplication) {
    reveal(element, in: app)
    let value = enabled ? "1" : "0"
    if element.value as? String != value {
      element.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    }
    XCTAssertEqual(element.value as? String, value)
  }

  @MainActor
  private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
    XCTAssertTrue(element.exists || element.waitForExistence(timeout: 10), "Missing: \(element)")
    let scroller = app.scrollViews.firstMatch
    for _ in 0..<8 {
      if element.isHittable { break }
      guard scroller.exists else { break }
      if element.frame.midY < scroller.frame.minY { scroller.swipeDown() }
      else { scroller.swipeUp() }
    }
    XCTAssertTrue(element.isHittable, "Not hittable: \(element)")
  }

  @MainActor
  private func openJournal(_ app: XCUIApplication) {
    tap(app.buttons["phone.tab.more"], in: app)
    tap(app.buttons["phone.section.transactions"], in: app)
  }

  @MainActor
  private func addDeposit(_ value: String, in app: XCUIApplication) {
    openJournal(app)
    let add = app.buttons["phone.booking.new"]
    XCTAssertTrue(add.waitForExistence(timeout: 10))
    add.tap()
    XCTAssertTrue(app.buttons["phone.task.cancel"].exists)
    XCTAssertFalse(app.buttons["phone.tab.more"].exists)

    let owner = app.buttons["phone.booking.owner"].firstMatch
    XCTAssertTrue(owner.waitForExistence(timeout: 10))
    owner.tap()
    app.buttons["Synthetisches Konto"].tap()

    let amount = app.textFields["Amount"]
    XCTAssertTrue(amount.waitForExistence(timeout: 10))
    amount.tap()
    amount.typeText(value)
    let save = app.buttons["phone.booking.save"]
    XCTAssertTrue(save.isEnabled && save.isHittable)
    save.tap()
  }

  @MainActor
  private func accessibilityText(_ element: XCUIElement) -> String {
    [element.label, element.value as? String ?? ""].joined(separator: " ")
  }

  @MainActor
  private func assertJournalAmount(_ amount: String, in app: XCUIApplication) {
    let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", amount)).firstMatch
    tap(row, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Transaction details")
  }

  @MainActor
  private func launch(language: String = "en", importFixtures: [String: String] = [:],
                      marketData: Bool = false, ppAccount: Bool = false, openExample: Bool = false,
                      observeFileLoading: Bool = false, reportDate: String? = nil) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["--phone-test-session", UUID().uuidString, "-interfaceLanguage", language,
                           "-AppleLanguages", "(\(language))"]
    if marketData { app.launchArguments.append("--phone-test-market-data") }
    if ppAccount { app.launchArguments.append("--phone-test-pp-account") }
    if openExample { app.launchArguments.append("--phone-test-open-example") }
    if observeFileLoading { app.launchArguments.append("--phone-test-observe-file-loading") }
    var environment = importFixtures
    environment["COCKPIT_TEST_REPORT_DATE"] = reportDate
    app.launchEnvironment = environment
    app.launch()
    return app
  }

  @MainActor
  private func importExample(_ app: XCUIApplication) {
    let open = app.buttons["phone.portfolio.example"]
    XCTAssertTrue(open.waitForExistence(timeout: 15))
    open.tap()
    XCTAssertTrue(app.buttons["phone.privacy"].waitForExistence(timeout: 15))
  }

  @MainActor
  private func assertExampleSecurity(_ app: XCUIApplication) {
    tap(app.buttons["phone.tab.securities"], in: app)
    let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Synthetische Beispielaktie")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10))
    row.tap()
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Synthetische Beispielaktie")
  }
}
