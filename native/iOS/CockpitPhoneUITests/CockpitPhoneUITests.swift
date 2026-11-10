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
  private func launch(language: String = "en") -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["--phone-test-session", UUID().uuidString, "-interfaceLanguage", language,
                           "-AppleLanguages", "(\(language))"]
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
