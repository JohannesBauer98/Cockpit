import XCTest

final class CockpitPhoneUITests: XCTestCase {
  @MainActor
  func testSampleImportAndReopen() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    assertExampleSecurity(app)

    app.terminate()
    app.launch()
    let recent = app.buttons["phone.portfolio.recent"].firstMatch
    XCTAssertTrue(recent.waitForExistence(timeout: 15))
    recent.tap()
    assertExampleSecurity(app)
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
    app.buttons["Transactions"].tap()
    let add = app.buttons["phone.booking.new"]
    XCTAssertTrue(add.waitForExistence(timeout: 10))
    add.tap()

    let owner = app.buttons["phone.booking.owner"].firstMatch
    XCTAssertTrue(owner.waitForExistence(timeout: 10))
    owner.tap()
    app.buttons["Synthetisches Konto"].tap()

    let amount = app.textFields["Amount"]
    XCTAssertTrue(amount.waitForExistence(timeout: 10))
    amount.tap()
    amount.typeText("17.25")
    let save = app.buttons["phone.booking.save"]
    for _ in 0..<3 where !save.isHittable { app.scrollViews.firstMatch.swipeUp() }
    XCTAssertTrue(save.isEnabled && save.isHittable)
    save.tap()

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
    ])
    importExample(app)
    openTransfer(app)
    tap(app.buttons["phone.import.csv"], in: app)
    app.buttons["phone.import.account"].tap()
    app.buttons["Synthetisches Konto · EUR"].tap()
    app.staticTexts["phone.import.columns"].tap()

    for (key, text) in [("date", "BookingDay"), ("type", "Kind"), ("amount", "Settlement")] {
      let field = app.textFields["phone.import.column." + key]
      tap(field, in: app)
      field.typeText(text)
    }
    tap(app.buttons["phone.import.choose"], in: app)
    XCTAssertTrue(app.buttons["phone.import.commit"].waitForExistence(timeout: 10))
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Import preview")
    tap(app.buttons["phone.import.commit"], in: app)
    app.buttons["Transactions"].tap()
    assertJournalAmount("41,73", in: app)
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
    app.buttons["Transactions"].tap()
    assertJournalAmount("37,25", in: app)
    let title = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Second test account")).firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 10))
  }

  @MainActor
  func testClassificationAndRebalancing() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.allocation"], in: app)
    app.buttons["Classifications"].tap()
    tap(app.buttons["New Classification"], in: app)
    let taxonomy = app.textFields["Classification Name"]
    tap(taxonomy, in: app)
    taxonomy.typeText("Equity target\n")

    tap(app.buttons["Create Subcategory"], in: app)
    app.scrollViews.firstMatch.swipeDown()
    let target = app.textFields["Target Weight in %"]
    tap(target, in: app)
    target.typeText(XCUIKeyboardKey.delete.rawValue + "100")

    tap(app.staticTexts["Add assignments"], in: app)
    let security = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Synthetische Beispielaktie")).firstMatch
    tap(security, in: app)
    XCTAssertTrue(app.textFields["Weight for Synthetische Beispielaktie in percent"].exists)
    tap(app.buttons["Save"], in: app)
    XCTAssertTrue(app.staticTexts["Current Distribution"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["Desired Distribution"].exists)

    tap(app.buttons["Rebalancing"], in: app)
    tap(app.buttons["Calculate"], in: app)
    XCTAssertTrue(app.staticTexts["Proposed changes"].waitForExistence(timeout: 15))
  }

  @MainActor
  func testDashboardUsesSavedChartProfileAndLayout() {
    continueAfterFailure = false
    let app = launch()
    importExample(app)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.dashboards"], in: app)
    tap(app.buttons["Chart Profiles"], in: app)
    tap(app.buttons["New Profile"], in: app)
    let profile = app.textFields["Profile Name"]
    tap(profile, in: app)
    profile.typeText(" Mobile")
    let profileName = profile.value as? String ?? ""
    XCTAssertTrue(profileName.contains("Mobile"))
    tap(app.buttons["Actions for Net Inflows"], in: app)
    app.buttons["Move series up"].tap()
    tap(app.buttons["phone.profiles.save"], in: app)

    tap(app.buttons["Add Dashboard"], in: app)
    let dashboard = app.textFields["Name"]
    tap(dashboard, in: app)
    dashboard.typeText("Mobile dashboard\n")
    tap(app.buttons["phone.dashboard.widget.0.0"], in: app)
    let label = app.textFields["Label"]
    XCTAssertTrue(label.waitForExistence(timeout: 10))
    label.tap()
    label.typeText("Configured value chart")
    let picker = app.buttons["chart.profile.picker"].firstMatch
    tap(picker, in: app)
    app.buttons[profileName].tap()
    app.buttons["Done"].tap()

    tap(app.buttons["Add Column"], in: app)
    app.scrollViews.firstMatch.swipeDown()
    tap(app.buttons["phone.dashboard.widget.menu.0.0"], in: app)
    app.buttons["To End of Column 2"].tap()
    XCTAssertTrue(app.buttons["phone.dashboard.widget.1.0"].exists)
    tap(app.buttons["phone.dashboard.save"], in: app)
    XCTAssertTrue(app.staticTexts["Configured value chart"].waitForExistence(timeout: 15))
    tap(app.buttons["Edit Dashboard"], in: app)
    XCTAssertFalse(app.buttons["phone.dashboard.widget.0.0"].exists)
    tap(app.buttons["phone.dashboard.widget.1.0"], in: app)
    XCTAssertEqual(app.textFields["Label"].value as? String, "Configured value chart")
    XCTAssertTrue(app.buttons["chart.profile.picker"].firstMatch.waitForExistence(timeout: 10))
    let selection = [picker.label, picker.value as? String ?? ""].joined(separator: " ")
    XCTAssertTrue(selection.contains(profileName), selection)
    XCTAssertFalse(selection.contains("Automatic"), selection)
  }

  @MainActor
  private func openTransfer(_ app: XCUIApplication) {
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.transfer"], in: app)
  }

  @MainActor
  private func tap(_ element: XCUIElement, in app: XCUIApplication) {
    XCTAssertTrue(element.waitForExistence(timeout: 10))
    for _ in 0..<8 where !element.isHittable { app.scrollViews.firstMatch.swipeUp() }
    XCTAssertTrue(element.isHittable)
    element.tap()
  }

  @MainActor
  private func assertJournalAmount(_ amount: String, in app: XCUIApplication) {
    let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", amount)).firstMatch
    tap(row, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Transaction details")
  }

  @MainActor
  private func launch(language: String = "en", importFixtures: [String: String] = [:]) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["--phone-test-session", UUID().uuidString, "-interfaceLanguage", language,
                           "-AppleLanguages", "(\(language))"]
    app.launchEnvironment = importFixtures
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
    app.buttons["Securities"].tap()
    let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Synthetische Beispielaktie")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10))
    row.tap()
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Security Details")
  }
}
