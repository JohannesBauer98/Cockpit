import UIKit
import XCTest

extension CockpitPhoneUITests {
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
    let app = launch()
    tap(app.buttons["Get started"], in: app)
    let progress = app.descendants(matching: .any).matching(identifier: "phone.tour.progress").firstMatch
    let next = app.buttons["phone.tour.next"]
    XCTAssertTrue(progress.label.contains("Step 1 of 6"), progress.label)
    tap(next, in: app)
    XCTAssertTrue(progress.label.contains("Step 2 of 6"), progress.label)
    XCTAssertTrue(app.buttons["phone.tour.destination"].exists)
    tap(app.buttons["phone.tour.previous"], in: app)
    XCTAssertTrue(progress.label.contains("Step 1 of 6"), progress.label)
    tap(app.buttons["phone.tour.skip"], in: app)
    importExample(app)

    tap(app.buttons["More"], in: app)
    tap(app.buttons["phone.section.settings"], in: app)
    tap(app.buttons["Get started"], in: app)
    for _ in 0..<4 { tap(next, in: app) }
    XCTAssertTrue(progress.label.contains("Step 5 of 6"), progress.label)
    tap(app.buttons["phone.tour.destination"], in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Allocation")
    tap(app.buttons["Back"], in: app)
    XCTAssertTrue(progress.label.contains("Step 5 of 6"), progress.label)
    tap(next, in: app)
    tap(next, in: app)
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Settings")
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
    XCTAssertTrue(app.staticTexts["Blank before restore"].firstMatch.waitForExistence(timeout: 10))

    openTransfer(app)
    tap(app.buttons["phone.import.restore-backup"], in: app)
    pickBackup(app, folder: folder)
    XCTAssertTrue(app.buttons["phone.backup.apply"].waitForExistence(timeout: 15), app.debugDescription)
    app.buttons["Cancel"].tap()
    XCTAssertTrue(app.staticTexts["Blank before restore"].exists)

    tap(app.buttons["phone.import.restore-backup"], in: app)
    pickBackup(app, folder: folder)
    tap(app.buttons["phone.backup.apply"], in: app)
    XCTAssertTrue(app.staticTexts["synthetic"].firstMatch.waitForExistence(timeout: 15), app.debugDescription)
    app.buttons["More"].tap()
    tap(app.buttons["phone.section.settings"], in: app)
    tap(app.buttons["History"], in: app)
    let undo = app.buttons["Undo Last Change"]
    let redo = app.buttons["Redo Change"]
    tap(undo, in: app)
    XCTAssertTrue(app.staticTexts["Blank before restore"].firstMatch.waitForExistence(timeout: 10))
    tap(redo, in: app)
    XCTAssertTrue(app.staticTexts["synthetic"].firstMatch.waitForExistence(timeout: 10))
    tap(undo, in: app)
    XCTAssertTrue(app.staticTexts["Blank before restore"].firstMatch.waitForExistence(timeout: 10))

    app.buttons["Overview"].tap()
    openPortfolioSwitcher(app)
    tap(app.buttons["Open a backup"], in: app)
    pickBackup(app, folder: folder)
    XCTAssertTrue(app.staticTexts["synthetic"].firstMatch.waitForExistence(timeout: 15), app.debugDescription)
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

    openPortfolioSwitcher(app)
    tap(app.buttons["phone.portfolio.link"], in: app)
    pickBackup(app, folder: folder)
    XCTAssertTrue(app.staticTexts["synthetic"].firstMatch.waitForExistence(timeout: 15), app.debugDescription)
    addDeposit("71.28", in: app)
    assertJournalAmount("71,28", in: app)
    tap(app.buttons["More"], in: app)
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
      XCTAssertTrue(app.buttons["phone.tab.more"].waitForExistence(timeout: 10))
      XCTAssertTrue(app.buttons["phone.tab.more"].isHittable, app.debugDescription)
      XCTAssertFalse(app.descendants(matching: .any)["phone.export.saved"].exists,
        "Cancelling must not report that a file was saved")
      XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Import & Export")
      XCTAssertTrue(app.staticTexts["synthetic"].firstMatch.exists)
    }
    openJournal(app)
    assertJournalAmount("12,34", in: app)
  }
}
