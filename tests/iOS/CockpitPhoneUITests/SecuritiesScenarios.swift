import UIKit
import XCTest

extension CockpitPhoneUITests {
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
    let privacy = app.buttons["phone.privacy"]
    let eye = privacy.frame
    XCTAssertLessThanOrEqual(title.frame.height, back.height)
    XCTAssertGreaterThanOrEqual(title.frame.minX, back.maxX)
    XCTAssertLessThanOrEqual(title.frame.maxX, eye.minX)

    let viewport = CGRect(x: back.maxX + 8, y: back.minY,
      width: eye.minX - back.maxX - 16, height: back.height)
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
    XCTAssertEqual(app.buttons["Back"].frame, back)
    for (name, screenshot) in [("Long title before moving", first), ("Long title after moving", moved ?? first)] {
      let attachment = XCTAttachment(screenshot: screenshot)
      attachment.name = name
      attachment.lifetime = .keepAlways
      add(attachment)
    }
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
  func testMarketFreshnessShowsTheQuoteDateUsedForValuation() {
    continueAfterFailure = false
    let app = launch(marketData: true)
    importExample(app)
    XCTAssertTrue(app.descendants(matching: .any)["chart.wealth.plot"].firstMatch.waitForExistence(timeout: 15))
    tap(app.buttons["phone.report.settings"], in: app)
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
    assertExampleSecurity(app)
    tap(app.buttons["Edit"], in: app)
    tap(app.switches["Active"], in: app)
    tap(app.buttons["Save"], in: app)
    app.buttons["Securities"].tap()
    let asset = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Synthetische Beispielaktie")).firstMatch
    XCTAssertTrue(app.staticTexts["No securities found"].waitForExistence(timeout: 10))
    XCTAssertFalse(asset.exists)

    app.buttons["More"].tap()
    tap(app.buttons["phone.section.settings"], in: app)
    tap(app.switches["Show Inactive Items"], in: app)
    app.buttons["Securities"].tap()
    XCTAssertTrue(asset.waitForExistence(timeout: 10))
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
    tap(old, in: app)
    old.typeText("1")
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
}
