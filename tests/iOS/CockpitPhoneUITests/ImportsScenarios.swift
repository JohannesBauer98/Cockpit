import UIKit
import XCTest

extension CockpitPhoneUITests {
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
    XCTAssertTrue(app.staticTexts["Other portfolio"].firstMatch.waitForExistence(timeout: 15))

    openPortfolioSwitcher(app)
    let example = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@",
      "phone.portfolio.recent", "synthetic")).firstMatch
    tap(example, in: app)
    XCTAssertTrue(app.staticTexts["synthetic"].firstMatch.waitForExistence(timeout: 15))

    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["phone.privacy"].waitForExistence(timeout: 15))
    XCTAssertFalse(app.buttons["phone.portfolio.recent"].exists)
    assertExampleSecurity(app)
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
    tap(app.buttons["Save"], in: app)
    openTransfer(app)
    tap(app.buttons["phone.import.xml"], in: app)
    pickSavedFile(app, folder: folder, filePrefix: "Cockpit")
    tap(app.buttons["phone.xml.cancel"], in: app)
    XCTAssertTrue(app.staticTexts["Existing portfolio before XML"].firstMatch.exists)

    tap(app.buttons["phone.import.xml"], in: app)
    pickSavedFile(app, folder: folder, filePrefix: "Cockpit")
    tap(app.buttons["phone.xml.apply"], in: app)
    openJournal(app)
    assertJournalAmount("73,21", in: app)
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
    }
    tap(app.buttons["phone.import.choose"], in: app)
    XCTAssertTrue(app.buttons["phone.import.commit"].waitForExistence(timeout: 10))
    XCTAssertEqual(app.staticTexts["phone.page.title"].label, "Import preview")
    tap(app.buttons["phone.import.commit"], in: app)
    openJournal(app)
    assertJournalAmount("41,73", in: app)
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
}
