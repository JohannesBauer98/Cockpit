import AppContracts
import Combine
import Foundation
import PortfolioMarketData
import SwiftUI
#if os(iOS)
import SafariServices
import UIKit
#endif

@MainActor final class PhonePPAccountSession: ObservableObject {
  let authentication: PPAuthentication
  private let preview: Bool
  private let openAuthorization: (URL, (URL) -> Void) -> Bool
  private var signInTask: Task<Void, Never>?
  @Published private(set) var authorizationURL: URL?
  @Published private(set) var signedIn: Bool
  @Published private(set) var signingIn = false
  @Published private(set) var signingOut = false
  @Published private(set) var status: String?
  @Published private(set) var error: String?

  init(authentication: PPAuthentication = PPAuthentication(), preview: Bool,
       openAuthorization: @escaping (URL, (URL) -> Void) -> Bool = { url, present in
         present(url)
         return true
       }) {
    self.authentication = authentication
    self.preview = preview
    self.openAuthorization = openAuthorization
    signedIn = !preview && authentication.hasSession
  }

  func signIn() {
    guard !preview, !signedIn, !signingIn, !signingOut else { return }
    signingIn = true
    status = nil
    error = nil
    signInTask = Task {
      defer {
        authorizationURL = nil
        signingIn = false
        signedIn = authentication.hasSession
        signInTask = nil
      }
      do {
        try Task.checkCancellation()
        try await authentication.signIn { requested in
          openAuthorization(requested) { authorizationURL = $0 }
        }
        status = L10n.text("Signed in with Portfolio Performance ID")
      } catch is CancellationError {
        status = L10n.text("Sign-in canceled")
      } catch { self.error = L10n.legacyText(error.localizedDescription) }
    }
  }

  func cancelSignIn() {
    guard signingIn else { return }
    signInTask?.cancel()
    authentication.cancelSignIn()
    authorizationURL = nil
  }

  func signOut() {
    guard !preview, signedIn, !signingIn, !signingOut else { return }
    signingOut = true
    status = nil
    error = nil
    Task {
      defer {
        signingOut = false
        signedIn = authentication.hasSession
      }
      do {
        try await authentication.signOut()
        status = L10n.text("Signed out of the PP quote service")
      } catch { self.error = L10n.legacyText(error.localizedDescription) }
    }
  }
}

struct PhonePPAccount: View {
  @ObservedObject var account: PhonePPAccountSession

  var body: some View {
    PhoneCard {
      PhoneRow(title: "Portfolio Performance", detail: L10n.text("Quote service access"), symbol: "person.crop.circle")
      Text(L10n.text("Sign-in opens Safari. Credentials are stored in the Keychain on this device."))
        .font(.footnote).foregroundStyle(.secondary).padding([.horizontal, .bottom], 13)
    }
    if account.signingIn {
      ProgressView(L10n.text("Signing in through the browser"))
      PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: account.cancelSignIn)
        .accessibilityIdentifier("phone.pp.cancel")
    } else if account.signedIn {
      Text(L10n.text("Signed in with Portfolio Performance ID"))
        .font(.footnote).foregroundStyle(.secondary)
      PhoneAction(title: L10n.text("Sign Out"), symbol: "person.crop.circle.badge.minus",
        prominent: false, action: account.signOut)
        .disabled(account.signingOut).accessibilityIdentifier("phone.pp.sign-out")
    } else {
      PhoneAction(title: L10n.text("Sign In with PP ID …"), symbol: "person.crop.circle.badge.checkmark",
        action: account.signIn).accessibilityIdentifier("phone.pp.sign-in")
    }
    if let status = account.status, !account.signedIn {
      Text(status).font(.footnote).foregroundStyle(.secondary)
    }
    if let error = account.error {
      Label(error, systemImage: "exclamationmark.circle").font(.footnote)
    }
  }
}

#if os(iOS)
/// The provider registers an HTTP loopback redirect. Safari stays in a modal
/// above Cockpit, leaving the shared loopback listener available for that redirect.
struct PhonePPBrowser: UIViewControllerRepresentable {
  @ObservedObject var account: PhonePPAccountSession

  func makeUIViewController(context: Context) -> Presenter {
    Presenter(account: account)
  }

  func updateUIViewController(_ presenter: Presenter, context: Context) {
    presenter.update(account.authorizationURL)
  }

  final class Presenter: UIViewController, SFSafariViewControllerDelegate {
    private let account: PhonePPAccountSession
    private var requested: URL?
    private var presentedURL: URL?
    private var browser: SFSafariViewController?

    init(account: PhonePPAccountSession) {
      self.account = account
      super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(account:)") }

    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      presentIfNeeded()
    }

    func update(_ url: URL?) {
      requested = url
      Task { @MainActor [weak self] in self?.presentIfNeeded() }
    }

    private func presentIfNeeded() {
      guard let url = requested else {
        presentedURL = nil
        if let browser, browser.presentingViewController != nil, !browser.isBeingDismissed {
          browser.dismiss(animated: true)
        }
        browser = nil
        return
      }
      guard let host = viewIfLoaded?.window?.rootViewController else { return }
      if presentedURL == url {
        // UIKit can restore this host before Safari's dismissal delegate is
        // delivered. An authorization request must never reopen its browser.
        if let browser, browser.presentingViewController == nil, !browser.isBeingPresented {
          account.cancelSignIn()
        }
        return
      }
      guard browser == nil, host.presentedViewController == nil else { return }
      presentedURL = url
      let browser = SFSafariViewController(url: url)
      browser.delegate = self
      browser.dismissButtonStyle = .cancel
      self.browser = browser
      host.present(browser, animated: true)
    }

    nonisolated func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
      Task { @MainActor [weak self] in
        guard let self, controller === browser else { return }
        account.cancelSignIn()
      }
    }
  }
}
#endif

#if DEBUG && os(iOS)
/// The UI test uses the real local callback and a synthetic token endpoint, with no Keychain writes.
@MainActor final class PhoneTestPPStorage: PPTokenStorage {
  private var token: String?

  func contains() -> Bool { token != nil }
  func read() throws -> String? { token }
  func write(_ token: String) throws { self.token = token }
  func delete() throws { token = nil }

  static func account() -> PhonePPAccountSession {
    let authentication = PPAuthentication(tokenStorage: PhoneTestPPStorage(), transport: { request in
      try await Task.sleep(for: .milliseconds(450))
      let url = request.url!
      let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
      let json = url.path.hasSuffix("revocation") ? "{}"
        : #"{"access_token":"synthetic-access","refresh_token":"synthetic-refresh","expires_in":3600}"#
      return (Data(json.utf8), response)
    })
    var attempts = 0
    return PhonePPAccountSession(authentication: authentication, preview: false, openAuthorization: { url, present in
      attempts += 1
      // Leave the second listener waiting so Cockpit's own Cancel action can stop it.
      if attempts > 1 { return true }
      let fields = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
      guard let redirect = fields.first(where: { $0.name == "redirect_uri" })?.value,
        let state = fields.first(where: { $0.name == "state" })?.value,
        var callback = URLComponents(string: redirect)
      else { return false }
      callback.queryItems = [URLQueryItem(name: "code", value: "synthetic-code"),
        URLQueryItem(name: "state", value: state)]
      guard let callbackURL = callback.url else { return false }
      present(callbackURL)
      return true
    })
  }
}
#endif
