import Foundation
import PortfolioMarketData

@MainActor private final class MemoryTokenStorage: PPTokenStorage {
  var token: String?
  init(_ token: String? = nil) { self.token = token }
  func contains() -> Bool { token != nil }
  func read() throws -> String? { token }
  func write(_ token: String) throws { self.token = token }
  func delete() throws { token = nil }
}

private actor OAuthServiceStub {
  var requests: [URLRequest] = []
  var delayTokens = false
  var pending: [CheckedContinuation<(Data, URLResponse), Error>] = []
  func setDelay(_ value: Bool) { delayTokens = value }
  func pendingCount() -> Int { pending.count }
  func requestCount() -> Int { requests.count }
  func lastRequest() -> URLRequest? { requests.last }
  func reply(_ request: URLRequest) -> (Data, URLResponse) {
    let response = HTTPURLResponse(
      url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [:])!
    let json =
      request.url!.path.hasSuffix("revocation")
      ? "{}"
      : #"{"access_token":"test-access","refresh_token":"rotated+&token","token_type":"Bearer","expires_in":3600}"#
    return (Data(json.utf8), response)
  }
  func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
    guard request.url?.scheme == "https",
      request.url?.host == "accounts.portfolio-performance.info", request.httpMethod == "POST"
    else {
      throw CheckFailure(description: "OAuth verwendet einen unerwarteten Endpoint")
    }
    requests.append(request)
    if delayTokens && request.url!.path.hasSuffix("/token") {
      return try await withCheckedThrowingContinuation { pending.append($0) }
    }
    return reply(request)
  }
  func releaseFirst() {
    guard !pending.isEmpty else { return }
    let request = requests.first { $0.url!.path.hasSuffix("/token") }!
    pending.removeFirst().resume(returning: reply(request))
  }
}

private func waitForTokenRequest(_ service: OAuthServiceStub) async throws {
  for _ in 0..<500 {
    if await service.pendingCount() > 0 { return }
    try await Task.sleep(for: .milliseconds(10))
  }
  throw CheckFailure(description: "Lokaler OAuth-Test hat keine Tokenanfrage erhalten")
}

@MainActor func runAuthenticationChecks() async throws -> Int {
  let storage = MemoryTokenStorage("initial-refresh")
  let service = OAuthServiceStub()
  let auth = PPAuthentication(tokenStorage: storage, transport: { try await service.send($0) })
  let token = try await auth.apiAccessToken()
  let request = await service.lastRequest()!
  let body = String(data: request.httpBody!, encoding: .utf8)!
  try require(
    token == "test-access" && storage.token == "rotated+&token"
      && body.contains("resource=https%3A%2F%2Fapi.portfolio-performance.info")
      && body.contains("grant_type=refresh_token"),
    "OAuth erneuert den API-Token für die richtige Ressource und speichert rotierte Refresh-Tokens")
  _ = try await auth.apiAccessToken()
  let count = await service.requestCount()
  try require(count == 1, "Gültiger API-Token vermeidet unnötige Refresh-Anfragen")
  try await auth.signOut()
  let revocation = await service.lastRequest()!
  try require(
    !auth.hasSession && revocation.url!.path.hasSuffix("/token/revocation")
      && String(data: revocation.httpBody!, encoding: .utf8)!.contains("token=rotated%2B%26token"),
    "Abmeldung entfernt den lokalen Token und widerruft den korrekt kodierten Refresh-Token")
  var rejected = false
  do { _ = try await auth.apiAccessToken() } catch { rejected = true }
  let missingCount = await service.requestCount()
  try require(
    rejected && missingCount == 2, "Fehlende Anmeldung löst keine externe Tokenanfrage aus")

  let racingStorage = MemoryTokenStorage("old-session")
  let racingService = OAuthServiceStub()
  await racingService.setDelay(true)
  let racingAuth = PPAuthentication(
    tokenStorage: racingStorage, transport: { try await racingService.send($0) })
  let refresh = Task { try await racingAuth.apiAccessToken() }
  try await waitForTokenRequest(racingService)
  try await racingAuth.signOut()
  await racingService.releaseFirst()
  rejected = false
  do { _ = try await refresh.value } catch { rejected = true }
  try require(
    rejected && racingStorage.token == nil,
    "Eine verspätete Refresh-Antwort stellt nach Abmeldung keine Sitzung wieder her")

  guard ProcessInfo.processInfo.environment["PP_LOCAL_OAUTH_CHECK"] == "1" else { return 5 }
  // Local TCP protocol test only: no browser, Keychain or real identity server.
  let loginStorage = MemoryTokenStorage()
  let loginService = OAuthServiceStub()
  let login = PPAuthentication(
    tokenStorage: loginStorage, transport: { try await loginService.send($0) })
  var callback: Task<(Int, Int), Error>?
  let timeout = Task {
    try? await Task.sleep(for: .seconds(8))
    if !Task.isCancelled { login.cancelSignIn() }
  }
  defer { timeout.cancel() }
  try await login.signIn { authorizationURL in
    let query = URLComponents(url: authorizationURL, resolvingAgainstBaseURL: false)!.queryItems!
    let state = query.first { $0.name == "state" }!.value!
    let redirect = query.first { $0.name == "redirect_uri" }!.value!
    callback = Task {
      var invalid = URLComponents(string: redirect)!
      invalid.queryItems = [
        .init(name: "state", value: "wrong"), .init(name: "code", value: "test-code"),
      ]
      let (_, first) = try await URLSession.shared.data(from: invalid.url!)
      invalid.queryItems = [
        .init(name: "state", value: state), .init(name: "code", value: "test-code"),
      ]
      let (_, second) = try await URLSession.shared.data(from: invalid.url!)
      return ((first as! HTTPURLResponse).statusCode, (second as! HTTPURLResponse).statusCode)
    }
    return true
  }
  let statuses = try await callback!.value
  try require(
    statuses.0 == 400 && statuses.1 == 200 && loginStorage.token == "rotated+&token",
    "Loopback-Server weist fremden State ab, nimmt den richtigen Callback an und schließt den lokalen Test-Login ab"
  )

  let delayedStorage = MemoryTokenStorage()
  let delayedService = OAuthServiceStub()
  await delayedService.setDelay(true)
  let delayedLogin = PPAuthentication(
    tokenStorage: delayedStorage, transport: { try await delayedService.send($0) })
  let loginTask = Task {
    try await delayedLogin.signIn { url in
      let query = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
      var callback = URLComponents(string: query.first { $0.name == "redirect_uri" }!.value!)!
      callback.queryItems = [
        .init(name: "state", value: query.first { $0.name == "state" }!.value!),
        .init(name: "code", value: "test-code"),
      ]
      let target = callback.url!
      Task { _ = try? await URLSession.shared.data(from: target) }
      return true
    }
  }
  try await waitForTokenRequest(delayedService)
  // Deliberately do not cancel the Task: the generation guard must reject a
  // successful but obsolete response after the public cancellation method.
  delayedLogin.cancelSignIn()
  await delayedService.releaseFirst()
  rejected = false
  do { try await loginTask.value } catch { rejected = true }
  try require(
    rejected && delayedStorage.token == nil,
    "Abbruch nach Callback verhindert erneute Anmeldung durch eine verspätete Code-Antwort")
  return 7
}

struct AuthenticationCheckSuite: CheckSuite {
  static let module: CheckModule = .authentication
  static let name = "authentication.authentication"
  static func run() async throws -> Int { try await runAuthenticationChecks() }
}
