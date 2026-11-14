import UIKit
import XCTest

final class CockpitPhoneUITests: XCTestCase {

  @MainActor
  func saveExportInLocalFiles(_ app: XCUIApplication, prefix: String) -> String {
    openLocalFiles(app)
    let folder = prefix + "-" + UUID().uuidString.prefix(8)
    let overflow = app.buttons.matching(NSPredicate(format: "identifier IN %@",
      ["TopOverflowBarButtonItem", "BottomOverflowBarButtonItem"])).firstMatch
    XCTAssertTrue(overflow.waitForExistence(timeout: 10), app.debugDescription)
    overflow.tap()
    app.buttons["New Folder"].firstMatch.tap()
    let field = app.textViews["DOC.inlineRenameField"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 10), app.debugDescription)
    field.typeText(folder + "\n")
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
  func pickBackup(_ app: XCUIApplication, folder: String) {
    pickSavedFile(app, folder: folder, filePrefix: "Cockpit-Backup")
  }

  @MainActor
  func pickSavedFile(_ app: XCUIApplication, folder: String, filePrefix: String) {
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
  func openLocalFiles(_ app: XCUIApplication) {
    let navigation = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"].firstMatch
    let local = app.staticTexts["On My iPhone"].firstMatch
    let localTitle = navigation.descendants(matching: .any)
      .matching(NSPredicate(format: "identifier != %@ AND label IN %@",
        "BackButton", ["On My iPhone", "On My iPhone, Actions Menu"])).firstMatch
    XCTAssertTrue(navigation.waitForExistence(timeout: 20), app.debugDescription)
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
  func addSyntheticProviderSecurity(_ app: XCUIApplication) {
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
  func enterQuote(_ value: String, in app: XCUIApplication) {
    let field = app.textFields["Quote in EUR"]
    tap(field, in: app)
    field.typeText(value)
    tap(app.buttons["Save"], in: app)
  }

  @MainActor
  func reopenPortfolio(_ app: XCUIApplication) {
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["phone.privacy"].waitForExistence(timeout: 15))
  }

  @MainActor
  func openAccounts(_ app: XCUIApplication) {
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.accounts"], in: app)
  }

  @MainActor
  func openPortfolioSwitcher(_ app: XCUIApplication) {
    tap(app.buttons["More"], in: app)
    tap(app.buttons["phone.manage.switch-portfolio"], in: app)
  }

  @MainActor
  func openQuoteRefresh(_ app: XCUIApplication) {
    tap(app.buttons["More"], in: app)
    tap(app.buttons["phone.section.settings"], in: app)
    tap(app.buttons["phone.settings.quote-refresh"], in: app)
  }

  @MainActor
  func openTransfer(_ app: XCUIApplication) {
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.transfer"], in: app)
  }

  @MainActor
  func tap(_ element: XCUIElement, in app: XCUIApplication) {
    reveal(element, in: app)
    element.tap()
  }

  @MainActor
  func dismissEditorKeyboard(in app: XCUIApplication) {
    let window = app.frame
    let visibleKeyboard = {
      app.keyboards.allElementsBoundByIndex.first { !$0.frame.intersection(window).isEmpty }
    }
    guard let keyboardFrame = visibleKeyboard()?.frame else { return }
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
    // iOS can retain the keyboard in the accessibility tree after moving it offscreen.
    let hidden = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
      visibleKeyboard() == nil
    }, object: nil)
    XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 5), .completed,
      "The editor keyboard still covers part of the window.")
  }

  @MainActor
  func saveBookingAndWait(in app: XCUIApplication) {
    dismissEditorKeyboard(in: app)
    let save = app.buttons["phone.booking.save"]
    tap(save, in: app)
    XCTAssertTrue(save.waitForNonExistence(timeout: 15), "The booking editor did not close after saving")
  }

  @MainActor
  func selectTaxonomyAsset(_ name: String, in app: XCUIApplication) {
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
  func setSwitch(_ element: XCUIElement, to enabled: Bool, in app: XCUIApplication) {
    reveal(element, in: app)
    let value = enabled ? "1" : "0"
    if element.value as? String != value {
      element.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    }
    XCTAssertEqual(element.value as? String, value)
  }

  @MainActor
  func reveal(_ element: XCUIElement, in app: XCUIApplication) {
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
  func openJournal(_ app: XCUIApplication) {
    tap(app.buttons["phone.tab.more"], in: app)
    tap(app.buttons["phone.section.transactions"], in: app)
  }

  @MainActor
  func addDeposit(_ value: String, in app: XCUIApplication) {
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
  func assertJournalAmount(_ amount: String, in app: XCUIApplication) {
    let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", amount)).firstMatch
    tap(row, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Transaction details")
  }

  @MainActor
  func launch(language: String = "en", importFixtures: [String: String] = [:],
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
  func importExample(_ app: XCUIApplication) {
    let open = app.buttons["phone.portfolio.example"]
    XCTAssertTrue(open.waitForExistence(timeout: 15))
    open.tap()
    XCTAssertTrue(app.buttons["phone.privacy"].waitForExistence(timeout: 15))
  }

  @MainActor
  func assertExampleSecurity(_ app: XCUIApplication) {
    tap(app.buttons["phone.tab.securities"], in: app)
    let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Synthetische Beispielaktie")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10))
    row.tap()
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Synthetische Beispielaktie")
  }
}
