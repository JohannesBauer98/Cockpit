import UIKit
import XCTest

extension CockpitPhoneUITests {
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
  func testLanguageSettingAppliesAfterRelaunch() {
    continueAfterFailure = false
    let app = launch()
    XCTAssertTrue(app.buttons["phone.portfolio.example"].waitForExistence(timeout: 15))
    XCTAssertFalse(app.buttons["phone.settings.language"].exists)
    importExample(app)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.settings"], in: app)
    tap(app.buttons["phone.settings.language"], in: app)
    tap(app.buttons["Deutsch"], in: app)
    app.terminate()
    let session = app.launchArguments[1]
    app.launchArguments = ["--phone-test-session", session, "-AppleLanguages", "(en)"]
    app.launch()
    XCTAssertFalse(app.buttons["phone.settings.language"].exists)
    XCTAssertTrue(app.buttons["Übersicht"].waitForExistence(timeout: 15), app.debugDescription)
    app.buttons["Mehr"].tap()
    tap(app.buttons["phone.section.settings"], in: app)
    tap(app.buttons["phone.settings.language"], in: app)
    tap(app.buttons["English"], in: app)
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
}
