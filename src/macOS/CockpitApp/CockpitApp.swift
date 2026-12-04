import AppContracts
import FeatureWalkthrough
import SwiftUI

@MainActor public func runCockpitApp() {
  if ScreenshotScenes.runIfRequested() { return }
  if Bundle.main.bundleIdentifier == AppIdentity.bundleIdentifier,
    ProcessInfo.processInfo.environment["COCKPIT_DATA_DIR"] == nil,
    Bundle.main.object(forInfoDictionaryKey: "CockpitDataDirectory") == nil
  {
    AppIdentity.migratePreferences()
  }
  CockpitApp.main()
}

private struct CockpitApp: App {
  @StateObject private var model: AppModel
  @StateObject private var walkthrough: WalkthroughCoordinator
  @StateObject private var sidebarPreferences = SidebarPreferences.live()
  @FocusedValue(\.customizeSidebar) private var customizeSidebar
  @FocusedValue(\.toggleSidebar) private var toggleSidebar
  @FocusedValue(\.openBookingImport) private var openBookingImport
  @NSApplicationDelegateAdaptor(PortfolioAppDelegate.self) private var appDelegate
  @AppStorage("hidesFinancialValues") private var hidesFinancialValues = false

  init() {
    // Capture first-install evidence before AppModel initializes the recent-file catalog.
    let preferences = WalkthroughPreferences.live()
    _walkthrough = StateObject(wrappedValue: WalkthroughCoordinator(preferences: preferences))
    _model = StateObject(wrappedValue: AppModel.live())
  }

  var body: some Scene {
    Window("Cockpit Portfolio", id: "portfolio") {
      WalkthroughWindow(
        model: model, walkthrough: walkthrough, hidesFinancialValues: $hidesFinancialValues,
        sidebarPreferences: sidebarPreferences)
        .frame(minWidth: 1080, minHeight: 700)
        .background {
          PortfolioWindowLifecycle(model: model)
            .frame(width: 0, height: 0)
        }
        .onAppear { appDelegate.attach(model) }
    }
    .defaultSize(width: 1360, height: 900)
    .windowStyle(.titleBar)
    .windowToolbarStyle(.unified(showsTitle: false))
    .environment(\.locale, AppLanguage.current.locale)
    .commands {
      CommandGroup(replacing: .newItem) {
        Group {
          Button(L10n.text("New Portfolio File …"), action: model.chooseNewDatabase).keyboardShortcut(
            "n")
          .disabled(model.isOpeningDatabase)
          Button(L10n.text("Open Portfolio File …"), action: model.chooseOpenDatabase)
            .keyboardShortcut("o")
            .disabled(model.isOpeningDatabase)
          Button(L10n.text("Close Portfolio File"), action: model.closeDatabase).disabled(
            !model.databaseReady || model.isOpeningDatabase)
          Divider()
          Menu(L10n.text("Import", key: "menu.import")) {
            Button(L10n.text("Transactions …")) { openBookingImport?() }
              .disabled(openBookingImport == nil)
            Button(L10n.text("Import PP XML …"), action: model.chooseImport).keyboardShortcut(
              "i", modifiers: [.command, .shift]
            )
          }.disabled(!model.databaseReady || model.isOpeningDatabase)
          Button(L10n.text("Export PP XML …"), action: model.chooseExport).keyboardShortcut(
            "e", modifiers: [.command, .shift]
          ).disabled(!model.databaseReady || model.isOpeningDatabase)
          Button(L10n.text("Back Up Database …"), action: model.chooseBackup).disabled(
            !model.databaseReady || model.isOpeningDatabase)
        }
      }
      CommandGroup(after: .undoRedo) {
        Group {
          Button(L10n.text("Undo Last Change")) { Task { await model.moveHistoryInBackground(redo: false) } }
            .disabled(!model.databaseReady || model.isOpeningDatabase || model.isSavingPortfolio || model.history.isEmpty)
          Button(L10n.text("Redo Change")) { Task { await model.moveHistoryInBackground(redo: true) } }
            .disabled(!model.databaseReady || model.isOpeningDatabase || model.isSavingPortfolio || !model.redoAvailable)
        }
      }
      CommandGroup(after: .toolbar) {
        Group {
          Button(hidesFinancialValues ? L10n.text("Show Values") : L10n.text("Hide Values")) {
            hidesFinancialValues.toggle()
          }
          .keyboardShortcut("h", modifiers: [.command, .shift])
          Button(L10n.text("Customize Sidebar")) { customizeSidebar?() }
            .disabled(customizeSidebar == nil || model.isOpeningDatabase)
          Divider()
          Button(L10n.text("Recalculate"), action: model.refresh).keyboardShortcut("r").disabled(
            !model.databaseReady || model.isOpeningDatabase)
        }
      }
      CommandGroup(replacing: .sidebar) {
        Button(L10n.text("Toggle Sidebar")) { toggleSidebar?() }
          .keyboardShortcut("s", modifiers: [.control, .command])
          .disabled(toggleSidebar == nil || model.isOpeningDatabase)
      }
      CommandGroup(replacing: .help) {
        Button(L10n.text("Replay Tour")) { walkthrough.replay() }
          .disabled(walkthrough.isPresented || model.isOpeningDatabase)
      }
    }
  }
}

@MainActor private final class PortfolioAppDelegate: NSObject, NSApplicationDelegate {
  private weak var model: AppModel?
  private var pendingDatabaseURL: URL?
  private var launchFinished = false
  private var handledStartup = false
  private var databaseOpening: Task<Void, Never>?

  func attach(_ model: AppModel) {
    self.model = model
    if let url = pendingDatabaseURL {
      pendingDatabaseURL = nil
      openRequestedDatabase(url)
    } else {
      openRecentAtStartup()
    }
  }

  func application(_ application: NSApplication, open urls: [URL]) {
    guard let url = urls.first(where: { $0.isFileURL && $0.pathExtension.lowercased() == "sqlite" })
    else { return }
    openRequestedDatabase(url)
  }

  private func openRequestedDatabase(_ url: URL) {
    handledStartup = true
    guard let model else {
      pendingDatabaseURL = url
      return
    }
    queueDatabaseOpen(url, model: model)
  }

  private func openRecentAtStartup() {
    guard launchFinished, !handledStartup, let model else { return }
    handledStartup = true
    guard !model.databaseReady, !model.isOpeningDatabase,
      let recent = model.recentPortfolios.filter({ $0.lastOpenedAt != nil })
        .max(by: { ($0.lastOpenedAt ?? .distantPast) < ($1.lastOpenedAt ?? .distantPast) }),
      recent.isAvailable else { return }
    queueDatabaseOpen(recent.url, model: model)
  }

  private func queueDatabaseOpen(_ url: URL, model: AppModel) {
    // Let the previous request leave the document session before opening an explicit Finder selection.
    let previous = databaseOpening
    previous?.cancel()
    databaseOpening = Task {
      await previous?.value
      guard !Task.isCancelled else { return }
      await model.openDatabase(url)
    }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    launchFinished = true
    openRecentAtStartup()
    #if DEBUG
    guard CommandLine.arguments.contains("--quit-on-stdin-eof"),
      ProcessInfo.processInfo.environment["COCKPIT_DATA_DIR"] != nil
    else { return }
    // The development runner owns the other end of stdin. Quit through the
    // normal AppKit lifecycle when it closes, including if the runner exits.
    DispatchQueue.global(qos: .utility).async {
      _ = FileHandle.standardInput.readDataToEndOfFile()
      DispatchQueue.main.async { NSApp.terminate(nil) }
    }
    #endif
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard model?.confirmLeavingDatabase() != false else { return .terminateCancel }
    model?.endDatabaseSession()
    return .terminateNow
  }
}

@MainActor func keepContentBelowTitleBar(_ window: NSWindow) {
  // With normal AppKit window chrome both panes are laid out in the content
  // rect. A scroll view cannot extend the workbench under the toolbar.
  if window.styleMask.contains(.fullSizeContentView) {
    window.styleMask.remove(.fullSizeContentView)
  }
  window.titlebarAppearsTransparent = false
  window.titlebarSeparatorStyle = .line
}

private struct PortfolioWindowLifecycle: NSViewRepresentable {
  let model: AppModel

  func makeNSView(context: Context) -> LifecycleView { LifecycleView(model: model) }
  func updateNSView(_ nsView: LifecycleView, context: Context) {}

  final class LifecycleView: NSView, NSWindowDelegate {
    private enum StartupPlacement { case pending, leavingRestoredFullScreen, placed }

    private weak var model: AppModel?
    private weak var trackedWindow: NSWindow?
    private var startupPlacement = StartupPlacement.pending
    // SwiftUI still handles the window delegate callbacks that we do not intercept.
    nonisolated(unsafe) private weak var previousDelegate: (any NSWindowDelegate)?

    init(model: AppModel) {
      self.model = model
      super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      guard window !== trackedWindow else { return }
      if trackedWindow?.delegate === self { trackedWindow?.delegate = previousDelegate }
      if window != nil || model?.portfolioWindow === trackedWindow {
        model?.portfolioWindow = window
      }
      trackedWindow = window
      previousDelegate = window?.delegate
      window?.delegate = self
      if let window {
        window.isRestorable = false
        keepContentBelowTitleBar(window)
        // SwiftUI installs the toolbar alongside the hosted view.
        DispatchQueue.main.async { [weak self, weak window] in
          guard let self, let window, self.window === window else { return }
          keepContentBelowTitleBar(window)
          placeStartupWindow(window)
        }
      }
    }

    private func placeStartupWindow(_ window: NSWindow) {
      guard startupPlacement == .pending, window === trackedWindow, window.isVisible, window.isKeyWindow,
        let screen = window.screen else { return }
      if window.styleMask.contains(.fullScreen) {
        // An older build may have left a saved full-screen window.
        startupPlacement = .leavingRestoredFullScreen
        window.toggleFullScreen(nil)
        return
      }
      startupPlacement = .placed
      window.setFrame(screen.visibleFrame, display: true)
    }

    override func responds(to selector: Selector!) -> Bool {
      super.responds(to: selector) || previousDelegate?.responds(to: selector) == true
    }

    override func forwardingTarget(for selector: Selector!) -> Any? {
      if let previousDelegate, previousDelegate.responds(to: selector) { return previousDelegate }
      return super.forwardingTarget(for: selector)
    }

    func windowDidBecomeKey(_ notification: Notification) {
      previousDelegate?.windowDidBecomeKey?(notification)
      guard let window = notification.object as? NSWindow else { return }
      DispatchQueue.main.async { [weak self, weak window] in
        if let window { self?.placeStartupWindow(window) }
      }
    }

    func windowDidExitFullScreen(_ notification: Notification) {
      previousDelegate?.windowDidExitFullScreen?(notification)
      guard startupPlacement == .leavingRestoredFullScreen, let window = notification.object as? NSWindow,
        window === trackedWindow else { return }
      startupPlacement = .pending
      placeStartupWindow(window)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
      guard previousDelegate?.windowShouldClose?(sender) != false else { return false }
      return model?.confirmLeavingDatabase() != false
    }

    func windowWillClose(_ notification: Notification) {
      model?.endDatabaseSession()
      previousDelegate?.windowWillClose?(notification)
    }
  }
}
