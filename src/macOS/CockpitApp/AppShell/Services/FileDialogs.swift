import AppContracts
import AppInterface
import AppKit
import AppSession
import Combine
import DesignSystem
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence
import UniformTypeIdentifiers

@MainActor final class FileDialogs: ObservableObject {
  weak var model: FeatureModel?
  private var documentStamp: DocumentStamp {
    DocumentStamp(
      identity: model?.documentIdentity ?? UUID(
        uuidString: "00000000-0000-0000-0000-000000000000")!,
      revision: model?.documentRevision ?? 0)
  }
  var confirmingDatabaseExit = false
  private var writingBackup = false
  weak var portfolioWindow: NSWindow?
  private var dataDirectory: URL {
    model?.dataDirectory ?? FileManager.default.temporaryDirectory
  }
  private var databaseReady: Bool {
    model?.databaseReady ?? false
  }
  private var document: PortfolioDocument {
    get { model?.document ?? PortfolioDocument() }
    set { model?.document = newValue }
  }
  private var documentIdentity: UUID {
    model?.documentIdentity ?? UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
  }
  private var error: String? {
    get { model?.error }
    set { model?.error = newValue }
  }
  private var status: String {
    get { model?.status ?? "" }
    set { model?.status = newValue }
  }
  func openDatabase(_ url: URL, replacing entry: RecentPortfolio? = nil) {
    Task { await model?.openDatabase(url, replacing: entry) }
  }
  private func createDatabase(_ url: URL) {
    let expected = documentStamp
    Task {
      guard documentStamp == expected else { return }
      await model?.createDatabase(url)
    }
  }
  func requireCurrentDocument(_ stamp: DocumentStamp) -> Bool {
    model?.requireCurrentDocument(stamp) ?? false
  }
  func exportXML(_ url: URL) { model?.exportXML(url) }
  private static func day(_ value: Date) -> String { ReportDate.day(value) }
  func confirmXMLReplacement(_ imported: PortfolioDocument, from url: URL) -> Bool {
    let alert = NSAlert()
    alert.messageText = L10n.text("Replace the open portfolio?")
    alert.informativeText = L10n.text(
      "The file “%@” contains %@ securities and %@ transactions. It will replace the data in “%@”. You can restore the current state with Undo.",
      url.lastPathComponent, String(imported.securities.count),
      String(imported.transactions.count), model?.projectName ?? "")
    alert.alertStyle = .warning
    alert.addButton(withTitle: L10n.text("Cancel"))
    alert.addButton(withTitle: L10n.text("Replace Portfolio"))
    return alert.runModal() == .alertSecondButtonReturn
  }
  func confirmLeavingDatabase() -> Bool {
    guard !confirmingDatabaseExit else { return false }
    guard databaseReady,
      model?.hasPendingImportDrafts == true || portfolioWindow?.attachedSheet != nil
    else { return true }
    confirmingDatabaseExit = true
    defer { confirmingDatabaseExit = false }
    let alert = NSAlert()
    alert.messageText = L10n.text("Discard open drafts?")
    alert.informativeText = L10n.text(
      "Saved changes will be kept. Open drafts and import previews will close."
    )
    alert.addButton(withTitle: L10n.text("Cancel")).keyEquivalent = "\u{1b}"
    let discard = alert.addButton(withTitle: L10n.text("Discard Drafts"))
    discard.hasDestructiveAction = true
    return alert.runModal() == .alertSecondButtonReturn
  }
  func chooseOpenDatabase() {
    chooseOpenDatabase(replacing: nil)
  }
  func chooseOpenDatabase(replacing entry: RecentPortfolio?) {
    guard model?.isOpeningDatabase != true else { return }
    let identity = documentIdentity
    let panel = NSOpenPanel()
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.allowedContentTypes = [UTType(filenameExtension: "sqlite") ?? .data]
    panel.message = L10n.text("Open a Cockpit database")
    if let entry { panel.directoryURL = entry.url.deletingLastPathComponent() }
    if panel.runModal() == .OK, let url = panel.url, identity == documentIdentity {
      openDatabase(url, replacing: entry)
    }
  }
  func chooseNewDatabase() {
    guard model?.isOpeningDatabase != true else { return }
    let identity = documentIdentity
    let directory = dataDirectory.appendingPathComponent("Portfolios", isDirectory: true)
    if DocumentSession.usesAppSandbox {
      chooseNewSandboxedDatabase(in: directory, identity: identity)
      return
    }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [UTType(filenameExtension: "sqlite") ?? .data]
    panel.nameFieldStringValue = L10n.text("My Portfolio.sqlite")
    panel.message = L10n.text("Choose a location for a new Cockpit database")
    do {
      try FileManager.default.createDirectory(
        at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      panel.directoryURL = directory
    } catch {
      panel.message = L10n.text(
        "The default folder is unavailable. Choose another location.")
    }
    if panel.runModal() == .OK, let url = panel.url, identity == documentIdentity {
      createDatabase(url)
    }
  }
  private func chooseNewSandboxedDatabase(in directory: URL, identity: UUID) {
    let alert = NSAlert()
    alert.messageText = L10n.text("New Portfolio File …")
    let nameField = NSTextField(string: L10n.text("My Portfolio"))
    nameField.frame.size.width = 280
    nameField.setAccessibilityLabel(L10n.text("Portfolio name"))
    alert.accessoryView = nameField
    alert.window.initialFirstResponder = nameField
    alert.addButton(withTitle: L10n.text("Create"))
    alert.addButton(withTitle: L10n.text("Cancel"))
    guard alert.runModal() == .alertFirstButtonReturn, identity == documentIdentity else { return }
    do {
      let name = try WorkbenchFormat.validatedName(nameField.stringValue, label: L10n.text("Portfolio name"))
      let fileName = name.replacingOccurrences(of: "/", with: "∕")
      let url = directory.appendingPathComponent(fileName).appendingPathExtension("sqlite")
      createDatabase(url)
    } catch { self.error = error.localizedDescription }
  }
  func chooseImport() {
    guard databaseReady else {
      error = L10n.text("The database is unavailable.")
      return
    }
    let stamp = documentStamp
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.xml]
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.message = L10n.text("Choose a Portfolio Performance XML file")
    if panel.runModal() == .OK, let url = panel.url, requireCurrentDocument(stamp) {
      Task { await model?.importXMLInBackground(url, expected: stamp) }
    }
  }
  func chooseExport() {
    let stamp = documentStamp
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.xml]
    panel.nameFieldStringValue = "Cockpit.xml"
    if panel.runModal() == .OK, let url = panel.url, requireCurrentDocument(stamp) {
      exportXML(url)
    }
  }
  func chooseBackup() {
    guard !writingBackup else { return }
    guard let backup = model?.prepareBackup?() else {
      error = L10n.text("The database is unavailable.")
      return
    }
    let stamp = documentStamp
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "Cockpit-\(Self.day(Date())).sqlite"
    if panel.runModal() == .OK, let url = panel.url, requireCurrentDocument(stamp) {
      writingBackup = true
      Task {
        defer { writingBackup = false }
        do {
          let access = url.startAccessingSecurityScopedResource()
          defer { if access { url.stopAccessingSecurityScopedResource() } }
          try await backup.writeInBackground(to: url)
          guard documentStamp == stamp else { return }
          error = nil
          status = L10n.text("Database backup created")
        } catch {
          if documentStamp == stamp { self.error = error.localizedDescription }
        }
      }
    }
  }
  func chooseRestore() {
    chooseRestore(expected: documentStamp)
  }
  func chooseRestore(expected stamp: DocumentStamp) {
    guard databaseReady else {
      error = L10n.text("The database is unavailable.")
      return
    }
    guard requireCurrentDocument(stamp) else { return }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.allowedContentTypes = [UTType(filenameExtension: "sqlite") ?? .data]
    panel.message = L10n.text(
      "Choose a Cockpit database backup. You can restore the current state with Undo."
    )
    if panel.runModal() == .OK, let url = panel.url {
      Task {
        do {
          let restored = try await Task.detached(priority: .userInitiated) {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            return try PortfolioStore.readBackup(url)
          }.value
          guard await model?.commitReplacementInBackground(restored.document, name: restored.name,
            description: "Datenbanksicherung wiederhergestellt", expected: stamp) == true else { return }
          status = L10n.text("Backup restored")
        } catch {
          if documentStamp == stamp { self.error = error.localizedDescription }
        }
      }
    }
  }
}
