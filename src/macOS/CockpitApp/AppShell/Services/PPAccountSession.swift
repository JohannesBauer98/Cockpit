import AppContracts
import AppInterface
import AppKit
import Combine
import DesktopComponents
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence
import UniformTypeIdentifiers

@MainActor final class PPAccountSession: ObservableObject {
  weak var model: FeatureModel?
  @Published var ppSignedIn = false
  @Published var ppSigningIn = false
  let ppAuthentication = PPAuthentication()
  var ppLoginTask: Task<Void, Never>?
  private var error: String? {
    get { model?.error }
    set { model?.error = newValue }
  }
  private var status: String {
    get { model?.status ?? "" }
    set { model?.status = newValue }
  }
  func signInToPP() {
    guard !ppSigningIn else { return }
    ppSigningIn = true
    ppLoginTask = Task {
      defer {
        ppSigningIn = false
        ppSignedIn = ppAuthentication.hasSession
      }
      do {
        try await ppAuthentication.signIn { NSWorkspace.shared.open($0) }
        status = L10n.text("Signed in with Portfolio Performance ID")
      } catch is CancellationError { status = L10n.text("Sign-in canceled") } catch {
        self.error = error.localizedDescription
      }
    }
  }
  func cancelPPSignIn() {
    ppLoginTask?.cancel()
    ppAuthentication.cancelSignIn()
  }
  func signOutOfPP() {
    Task {
      do {
        try await ppAuthentication.signOut()
        status = L10n.text("Signed out of the PP quote service")
      } catch { self.error = error.localizedDescription }
      ppSignedIn = ppAuthentication.hasSession
    }
  }
}
