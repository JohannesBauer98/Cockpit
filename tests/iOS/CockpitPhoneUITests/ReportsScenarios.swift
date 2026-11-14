import UIKit
import XCTest

extension CockpitPhoneUITests {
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
    let reportScope = app.buttons["phone.analysis.scope"]
    XCTAssertTrue(reportScope.exists)
    XCTAssertLessThan(reportScope.frame.maxY, period.frame.minY)
    XCTAssertLessThan(period.frame.maxY, chartBeforeMetrics.frame.minY)
    XCTAssertLessThan(chartBeforeMetrics.frame.maxY, metrics.frame.minY)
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
    XCTAssertTrue(detail.waitForExistence(timeout: 10))
    let left = plot.coordinate(withNormalizedOffset: CGVector(dx: 0.20, dy: 0.5))
    let right = plot.coordinate(withNormalizedOffset: CGVector(dx: 0.87, dy: 0.5))
    left.press(forDuration: 0.05, thenDragTo: right)
    let late = detail.label
    XCTAssertTrue(late.contains("€"), late)
    right.press(forDuration: 0.05, thenDragTo: left)
    let early = detail.label
    XCTAssertTrue(early.contains("€"), early)
    XCTAssertNotEqual(early, late)

    tap(app.buttons["phone.privacy"], in: app)
    left.press(forDuration: 0.05, thenDragTo: right)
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
  func testClassificationAndRebalancing() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.allocation"], in: app)
    let scope = app.buttons["phone.allocation.scope"]
    tap(scope, in: app)
    let search = app.textFields["phone.scope.search"]
    tap(search, in: app)
    search.typeText("Konto")
    XCTAssertFalse(app.buttons["Synthetisches Depot"].exists)
    tap(app.buttons["Synthetisches Konto"], in: app)
    XCTAssertTrue(scope.label.contains("Synthetisches Konto"))
    tap(scope, in: app)
    tap(app.buttons["Entire Portfolio"], in: app)
    app.buttons["Classifications"].tap()
    tap(app.buttons["New Classification"], in: app)
    let taxonomy = app.textFields["Classification Name"]
    tap(taxonomy, in: app)
    taxonomy.typeText("Equity target\n")

    tap(app.buttons["Create Subcategory"], in: app)
    app.scrollViews.firstMatch.swipeDown()
    let target = app.textFields["Target Weight in %"]
    tap(target, in: app)
    target.typeText(XCUIKeyboardKey.delete.rawValue + "70")
    dismissEditorKeyboard(in: app)

    app.scrollViews.firstMatch.swipeUp()
    tap(app.buttons["phone.taxonomy.add-assignments"], in: app)
    selectTaxonomyAsset("Synthetische Beispielaktie", in: app)
    XCTAssertTrue(app.textFields["Weight for Synthetische Beispielaktie in percent"].exists)

    for _ in 0..<3 { app.scrollViews.firstMatch.swipeDown() }
    tap(app.buttons["phone.taxonomy.category"], in: app)
    tap(app.buttons["Gesamt"], in: app)
    tap(app.buttons["Create Subcategory"], in: app)
    app.scrollViews.firstMatch.swipeDown()
    tap(target, in: app)
    target.typeText(XCUIKeyboardKey.delete.rawValue + "30")
    dismissEditorKeyboard(in: app)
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
    dismissEditorKeyboard(in: app)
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
    dismissEditorKeyboard(in: app)
    tap(app.buttons["Actions for Net Inflows"], in: app)
    app.buttons["Move series up"].tap()
    XCTAssertTrue(app.buttons["phone.profiles.save"].isHittable)
    tap(app.buttons["phone.profiles.save"], in: app)

    let label = app.textFields["dashboard.widget.label"]
    XCTAssertTrue(label.waitForExistence(timeout: 10), app.debugDescription)
    tap(label, in: app)
    label.typeText("Configured value chart")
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
    tap(app.buttons["Edit"], in: app)
    tap(name, in: app)
    name.typeText(" updated")
    tap(app.buttons["Save"], in: app)
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Temporary savings updated"))
      .firstMatch.waitForExistence(timeout: 10))
    tap(app.buttons["Edit"], in: app)
    tap(app.buttons["phone.entity.delete"], in: app)
    app.sheets.buttons["Delete"].tap()
    XCTAssertTrue(app.buttons["Add account"].waitForExistence(timeout: 10),
      app.staticTexts["phone.page.title"].label)
    XCTAssertFalse(newAccount.exists)

    let usedAccount = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Synthetisches Konto")).firstMatch
    tap(usedAccount, in: app)
    tap(app.buttons["Edit"], in: app)
    tap(app.buttons["phone.entity.delete"], in: app)
    app.sheets.buttons["Delete"].tap()
    XCTAssertTrue(app.staticTexts["Transactions, portfolios or investment plans use this account."]
      .waitForExistence(timeout: 10))
    XCTAssertTrue(name.exists)
  }
}
