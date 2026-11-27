#if os(macOS) && DEBUG
import AppKit
import AppContracts
import AppPresentation
import PortfolioCore
import PortfolioIO
import PortfolioPersistence
import SwiftUI

@MainActor public enum PhonePreviewRenderer {
  public static var sceneIDs: [String] { PhonePreviewScenes.ids }

  public static func verifyWorkflow(fixture: URL) async throws {
    let files = FileManager.default
    let workspace = files.temporaryDirectory.appendingPathComponent("CockpitPhoneCheck-" + UUID().uuidString)
    try files.createDirectory(at: workspace, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: workspace) }
    let phone = PhoneModel(directory: workspace.appendingPathComponent("phone"), sampleURL: fixture, preview: true)
    let source = PhoneModel(directory: workspace.appendingPathComponent("source"), sampleURL: fixture, preview: true)
    defer {
      source.session.endDatabaseSession()
      phone.session.endDatabaseSession()
    }
    func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
      if !condition() { throw ViewInputError(message) }
    }
    source.openSample()
    try check(source.isReady && source.error == nil, "Could not open the example on the source side.")
    let estate = [RealEstateProperty(name: "Synthetic rental", sharePercent: "75", debtFree: true,
      entries: [RealEstateEntry(kind: .valuation, name: "Appraisal", day: "2025-06-20", values: ["amount": "180000.25"])])]
    let seeded = await source.session.updateDocumentInBackground("Add a synthetic property") { $0.realEstate = estate }
    try check(seeded, "Could not add the Mac property to the source database.")
    let input = workspace.appendingPathComponent("MacBackup.sqlite")
    try source.session.prepareBackup()?.write(to: input)
    phone.loadBackup(input)
    for _ in 0..<250 {
      guard phone.fileLoad != nil else { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    try check(phone.fileLoad == nil && phone.isReady && phone.error == nil,
      "Could not open a backup containing real estate on the iPhone side.")
    try check(phone.document == source.document && phone.overview == source.overview,
      "The imported backup differs from the Mac document or report.")
    guard var row = phone.document.transactions.first(where: { $0.type == "DEPOSIT" }) else {
      throw ViewInputError("No editable deposit in the fixture.")
    }
    let original = row
    let stale = phone.stamp
    row.note = "Edited on iPhone"
    let saved = await phone.bookings.saveTransactionInBackground(row)
    try check(saved && phone.document.realEstate == estate,
      "Saving the edited booking must preserve the real estate records.")
    try check(!phone.session.requireCurrentDocument(stale), "A stale edit stamp was accepted.")
    phone.session.undo()
    try check(phone.document.transactions.first { $0.id == row.id } == original, "Undo did not restore the booking.")
    phone.session.redo()
    try check(phone.document.transactions.first { $0.id == row.id } == row, "Redo did not restore the edit.")
    let output = workspace.appendingPathComponent("PhoneBackup.sqlite")
    try phone.session.prepareBackup()?.write(to: output)
    let reopened = try PortfolioStore.openExisting(output)
    let reopenedDocument = try reopened.read()
    try check(reopenedDocument.transactions.first { $0.id == row.id } == row,
      "The edit was lost in the exported backup.")
    try check(reopenedDocument.realEstate == estate, "The exported backup must preserve the complete real estate records.")
    try check(source.document.transactions.first { $0.id == row.id } == original,
      "Editing the iPhone copy changed the source.")
    let context = ImportContext(accountId: row.ownerId, baseCurrency: row.currency, accountCurrency: row.currency)
    let csv = parseCSV("Datum;Typ;Betrag;Währung\n2025-06-30;DEPOSIT;100;EUR", context: context)
    let expected = phone.stamp
    try check(csv.errors.isEmpty && csv.transactions.count == 1, "The CSV example did not parse.")
    try check(phone.imports.commitImport(csv, expectedRevision: expected.revision, expectedIdentity: expected.identity),
      "The CSV preview did not commit.")
    try check(phone.imports.duplicateImportIds(csv).count == 1, "Duplicate detection missed a reimport.")
    try check(!phone.imports.commitImport(csv, expectedRevision: expected.revision, expectedIdentity: expected.identity),
      "An outdated import preview committed.")
  }

  public static func run(fixture: URL, output: URL, scenes: [String]) async throws {
    let files = FileManager.default
    let workspace = files.temporaryDirectory.appendingPathComponent("CockpitPhonePreview-" + UUID().uuidString)
    try files.createDirectory(at: workspace, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: workspace) }
    try files.createDirectory(at: output, withIntermediateDirectories: true)
    for id in scenes {
      let directory = workspace.appendingPathComponent(id)
      let (model, route, kind) = try PhonePreviewScenes.make(id, fixture: fixture, directory: directory)
      let scheme: ColorScheme = id.hasSuffix("-dark") ? .dark : .light
      let screen = VStack(spacing: 0) {
        HStack {
          Text("9:41").font(.subheadline.weight(.semibold))
          Spacer()
          Image(systemName: "cellularbars")
          Image(systemName: "wifi")
          Image(systemName: "battery.100percent")
        }.padding(.horizontal, 24).frame(height: 42)
          .background(PhoneTheme.surface(scheme)).accessibilityHidden(true)
        PhoneRootView(preview: model, route: route, kind: kind, sceneID: id)
        Capsule().fill(Color.primary.opacity(0.8)).frame(width: 122, height: 4)
          .frame(maxWidth: .infinity, minHeight: 17)
          .background(PhoneTheme.surface(scheme)).accessibilityHidden(true)
      }
      .frame(width: 393, height: 852)
      .environment(\.colorScheme, scheme)
      .transaction { $0.animation = nil; $0.disablesAnimations = true }
      let view = NSHostingView(rootView: screen)
      let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 393, height: 852),
        styleMask: [.borderless], backing: .buffered, defer: false)
      window.contentView = view
      window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
      window.ignoresMouseEvents = true
      window.orderBack(nil)
      defer { window.orderOut(nil); window.contentView = nil; model.session.endDatabaseSession() }
      try await Task.sleep(for: .milliseconds(150))
      view.layoutSubtreeIfNeeded()
      window.displayIfNeeded()
      guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
      else { throw CocoaError(.fileWriteUnknown) }
      view.cacheDisplay(in: view.bounds, to: bitmap)
      guard let png = bitmap.representation(using: .png, properties: [:])
      else { throw CocoaError(.fileWriteUnknown) }
      try png.write(to: output.appendingPathComponent(id + ".png"), options: .atomic)
      print(id)
    }
  }
}
#endif
