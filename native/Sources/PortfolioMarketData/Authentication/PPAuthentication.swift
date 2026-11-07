import CryptoKit
import Foundation
@preconcurrency import Network
import Security

/// Public OAuth client configuration from Portfolio Performance 0.90.0.
/// This is a public PKCE client, not a client secret. Tokens belong exclusively
/// to this app's Keychain service and never enter portfolio files or backups.
public enum PPOAuth {
  public static let clientID = "d6d0voq1w081sxty0qq7a"
  public static let issuer = "https://accounts.portfolio-performance.info/oidc"
  public static let resource = "https://api.portfolio-performance.info"

  public static func challenge(for verifier: String) -> String {
    Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }

  public static func authorizationURL(redirect: String, state: String, verifier: String) -> URL {
    var url = URLComponents(string: issuer + "/auth")!
    url.queryItems = [
      .init(name: "response_type", value: "code"), .init(name: "client_id", value: clientID),
      .init(name: "redirect_uri", value: redirect),
      .init(name: "scope", value: "openid offline_access"),
      .init(name: "prompt", value: "login consent"), .init(name: "state", value: state),
      .init(name: "code_challenge", value: challenge(for: verifier)),
      .init(name: "code_challenge_method", value: "S256"),
    ]
    return url.url!
  }

  public static func callbackCode(target: String, state: String) throws -> String {
    guard target.hasPrefix("/success?"),
      let url = URLComponents(string: "http://localhost" + target), url.path == "/success"
    else { throw MarketDataError.invalid("Ungültiger Anmelderückruf.") }
    let items = url.queryItems ?? []
    func unique(_ name: String) -> String? {
      let matches = items.filter { $0.name == name }
      return matches.count == 1 ? matches[0].value : nil
    }
    guard unique("state") == state else {
      throw MarketDataError.invalid("Die Anmeldung gehört nicht zu dieser Sitzung.")
    }
    guard !items.contains(where: { $0.name == "error" }), let code = unique("code"), !code.isEmpty,
      code.count < 4096
    else { throw MarketDataError.invalid("Die Anmeldung wurde nicht bestätigt.") }
    return code
  }

  static func randomString() throws -> String {
    var bytes = [UInt8](repeating: 0, count: 32)
    guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess
    else { throw MarketDataError.invalid("Sicherer Zufallswert konnte nicht erzeugt werden.") }
    return Data(bytes).base64EncodedString().replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
  }

  public static func formBody(_ fields: [String: String]) -> Data {
    let allowed = CharacterSet(
      charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    return Data(
      fields.sorted { $0.key < $1.key }.map {
        $0.key.addingPercentEncoding(withAllowedCharacters: allowed)! + "="
          + $0.value.addingPercentEncoding(withAllowedCharacters: allowed)!
      }.joined(separator: "&").utf8)
  }
}

/// Replaceable storage keeps protocol tests separate from the user's Keychain.
@MainActor public protocol PPTokenStorage: AnyObject {
  func contains() -> Bool
  func read() throws -> String?
  func write(_ token: String) throws
  func delete() throws
}
public typealias PPOAuthTransport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

@MainActor final class KeychainSecret: PPTokenStorage {
  let query: [String: Any]
  init(service: String = "de.johannes.cockpit.pp-oauth", account: String = "refresh-token") {
    query = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service, kSecAttrAccount as String: account,
    ]
  }

  func contains() -> Bool {
    SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
  }
  func read() throws -> String? {
    var request = query
    request[kSecReturnData as String] = true
    var result: CFTypeRef?
    let status = SecItemCopyMatching(request as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = result as? Data,
      let token = String(data: data, encoding: .utf8)
    else {
      throw MarketDataError.invalid(
        "Der Cockpit-Schlüsselbundeintrag ist nicht zugänglich (\(status)).")
    }
    return token
  }
  func write(_ token: String) throws {
    let attributes: [String: Any] = [kSecValueData as String: Data(token.utf8)]
    var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    if status == errSecItemNotFound {
      var item = query
      item.merge(attributes) { _, new in new }
      item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
      status = SecItemAdd(item as CFDictionary, nil)
    }
    guard status == errSecSuccess else {
      throw MarketDataError.invalid(
        "Zugangsdaten konnten nicht im Schlüsselbund gespeichert werden (\(status)).")
    }
  }
  func delete() throws {
    let status = SecItemDelete(query as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound
    else {
      throw MarketDataError.invalid(
        "Zugangsdaten konnten nicht aus dem Schlüsselbund entfernt werden (\(status)).")
    }
  }
}

private final class OAuthRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

@MainActor private final class OAuthCallbackServer {
  let listener: NWListener
  let state: String
  let redirect: String
  private var ready: CheckedContinuation<Void, Error>?
  private var result: CheckedContinuation<String, Error>?
  private var terminal: Result<String, Error>?
  private var connections: [NWConnection] = []

  init(port: UInt16, state: String) throws {
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(
      host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port)!)
    // requiredLocalEndpoint already carries the port. Passing on: as well
    // makes Network.framework reject the parameters with EINVAL.
    listener = try NWListener(using: parameters)
    self.state = state
    redirect = "http://localhost:\(port)/success"
  }
  func start() async throws {
    try await withCheckedThrowingContinuation { continuation in
      ready = continuation
      listener.stateUpdateHandler = { [weak self] state in
        Task { @MainActor in
          guard let self else { return }
          if case .ready = state {
            self.ready?.resume()
            self.ready = nil
          }
          if case .failed(let error) = state { self.finish(.failure(error)) }
        }
      }
      listener.newConnectionHandler = { [weak self] connection in
        Task { @MainActor in self?.receive(connection) }
      }
      listener.start(queue: DispatchQueue(label: "de.johannes.cockpit.oauth"))
    }
  }
  func code() async throws -> String {
    if let terminal { return try terminal.get() }
    return try await withCheckedThrowingContinuation { result = $0 }
  }
  func cancel() { finish(.failure(CancellationError())) }
  func timeout() {
    finish(.failure(MarketDataError.invalid("Die Anmeldung ist abgelaufen. Bitte erneut starten.")))
  }

  private func receive(_ connection: NWConnection) {
    guard terminal == nil, connections.count < 8 else {
      connection.cancel()
      return
    }
    connections.append(connection)
    connection.start(queue: DispatchQueue(label: "de.johannes.cockpit.oauth.connection"))
    read(connection, data: Data())
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(10))
      self?.close(connection)
    }
  }
  private func close(_ connection: NWConnection) {
    connection.cancel()
    connections.removeAll { $0 === connection }
  }
  private func read(_ connection: NWConnection, data: Data) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) {
      [weak self] chunk, _, done, error in
      Task { @MainActor in
        guard let self else {
          connection.cancel()
          return
        }
        var received = data
        if let chunk { received.append(chunk) }
        guard received.count <= 16384, error == nil else {
          self.close(connection)
          return
        }
        guard let request = String(data: received, encoding: .utf8), request.contains("\r\n\r\n")
        else {
          if done { self.close(connection) } else { self.read(connection, data: received) }
          return
        }
        let line = request.components(separatedBy: "\r\n")[0].split(separator: " ")
        let code =
          line.count == 3 && line[0] == "GET"
          ? try? PPOAuth.callbackCode(target: String(line[1]), state: self.state) : nil
        let body =
          code == nil
          ? "Ungültiger Rückruf. Bitte die Anmeldung in Cockpit fortsetzen."
          : "Anmeldung empfangen. Du kannst dieses Fenster schließen und zu Cockpit zurückkehren."
        let response =
          "HTTP/1.1 \(code == nil ? "400 Bad Request" : "200 OK")\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n\(body)"
        connection.send(
          content: Data(response.utf8),
          completion: .contentProcessed { [weak self] _ in
            Task { @MainActor in
              self?.close(connection)
              if let code { self?.finish(.success(code)) }
            }
          })
      }
    }
  }
  private func finish(_ value: Result<String, Error>) {
    guard terminal == nil else { return }
    terminal = value
    if let ready {
      switch value {
      case .failure(let error): ready.resume(throwing: error)
      case .success: ready.resume()
      }
      self.ready = nil
    }
    result?.resume(with: value)
    result = nil
    listener.cancel()
    connections.forEach { $0.cancel() }
    connections.removeAll()
  }
}

@MainActor public final class PPAuthentication {
  private var accessToken: String?
  private var expiry = Date.distantPast
  private var refreshing: (id: UUID, task: Task<String, Error>)?
  private var activeServer: OAuthCallbackServer?
  private var generation = 0
  private var signingIn = false
  private let session: URLSession
  private let storage: any PPTokenStorage
  private let transport: PPOAuthTransport?

  public init(tokenStorage: (any PPTokenStorage)? = nil, transport: PPOAuthTransport? = nil) {
    self.storage = tokenStorage ?? appKeychainSecret(service: "pp-oauth", account: "refresh-token")
    self.transport = transport
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpCookieStorage = nil
    configuration.timeoutIntervalForRequest = 35
    session = URLSession(
      configuration: configuration, delegate: OAuthRedirectGuard(), delegateQueue: nil)
  }
  public var hasSession: Bool { storage.contains() }

  public func signIn(openBrowser: (URL) -> Bool) async throws {
    guard !signingIn else {
      throw MarketDataError.invalid("Eine Anmeldung läuft bereits.")
    }
    generation += 1
    let attempt = generation
    signingIn = true
    refreshing?.task.cancel()
    refreshing = nil
    accessToken = nil
    expiry = .distantPast
    defer {
      if generation == attempt {
        signingIn = false
        activeServer = nil
      }
    }
    let state = try PPOAuth.randomString()
    let verifier = try PPOAuth.randomString()
    var server: OAuthCallbackServer?
    var lastFailure = ""
    for port in [UInt16(49968), 55968, 59968] {
      do {
        let candidate = try OAuthCallbackServer(port: port, state: state)
        activeServer = candidate
        let startingTimeout = Task {
          try? await Task.sleep(for: .seconds(5))
          if !Task.isCancelled { candidate.timeout() }
        }
        defer { startingTimeout.cancel() }
        try await withTaskCancellationHandler {
          try await candidate.start()
        } onCancel: {
          Task { @MainActor in candidate.cancel() }
        }
        guard generation == attempt else {
          candidate.cancel()
          throw CancellationError()
        }
        try Task.checkCancellation()
        server = candidate
        break
      } catch {
        if generation != attempt || Task.isCancelled { throw CancellationError() }
        lastFailure = error.localizedDescription
        continue
      }
    }
    guard let server else {
      throw MarketDataError.invalid(
        "Der lokale Anmeldeempfänger konnte nicht starten. \(lastFailure)")
    }
    activeServer = server
    let timeout = Task {
      try? await Task.sleep(for: .seconds(180))
      if !Task.isCancelled { server.timeout() }
    }
    defer {
      timeout.cancel()
      server.cancel()
      if generation == attempt { activeServer = nil }
    }
    guard
      openBrowser(
        PPOAuth.authorizationURL(redirect: server.redirect, state: state, verifier: verifier))
    else { throw MarketDataError.invalid("Der Anmeldebrowser konnte nicht geöffnet werden.") }
    let code = try await withTaskCancellationHandler {
      try await server.code()
    } onCancel: {
      Task { @MainActor in server.cancel() }
    }
    let tokens = try await tokenRequest([
      "grant_type": "authorization_code", "code": code,
      "code_verifier": verifier, "redirect_uri": server.redirect,
    ])
    guard generation == attempt else { throw CancellationError() }
    guard let refresh = tokens.refreshToken, !refresh.isEmpty else {
      throw MarketDataError.invalid("Der Dienst hat keine erneuerbare Anmeldung geliefert.")
    }
    try storage.write(refresh)
    accessToken = nil
    expiry = .distantPast
  }

  public func cancelSignIn() {
    guard signingIn else { return }
    generation += 1
    signingIn = false
    activeServer?.cancel()
    activeServer = nil
  }

  public func apiAccessToken() async throws -> String {
    if let accessToken, expiry.timeIntervalSinceNow > 60 { return accessToken }
    if let refreshing { return try await refreshing.task.value }
    guard !signingIn else {
      throw MarketDataError.invalid("Bitte zuerst die laufende Anmeldung abschließen.")
    }
    let attempt = generation
    let taskID = UUID()
    let task = Task { @MainActor in
      guard let refresh = try storage.read() else {
        throw MarketDataError.invalid(
          "Bitte unter Einstellungen mit der Portfolio Performance ID anmelden.")
      }
      let tokens = try await self.tokenRequest([
        "grant_type": "refresh_token", "refresh_token": refresh, "resource": PPOAuth.resource,
      ])
      guard self.generation == attempt else { throw CancellationError() }
      if let rotated = tokens.refreshToken { try storage.write(rotated) }
      self.accessToken = tokens.accessToken
      self.expiry = Date().addingTimeInterval(tokens.expiresIn ?? 300)
      return tokens.accessToken
    }
    refreshing = (taskID, task)
    defer { if refreshing?.id == taskID { refreshing = nil } }
    return try await task.value
  }

  public func signOut() async throws {
    cancelSignIn()
    generation += 1
    refreshing?.task.cancel()
    refreshing = nil
    accessToken = nil
    expiry = .distantPast
    let refresh = try storage.read()
    try storage.delete()
    if let refresh {
      var request = URLRequest(url: URL(string: PPOAuth.issuer + "/token/revocation")!)
      request.httpMethod = "POST"
      request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
      request.httpBody = PPOAuth.formBody(["client_id": PPOAuth.clientID, "token": refresh])
      let (_, response) = try await send(request)
      guard let response = response as? HTTPURLResponse, (200...299).contains(response.statusCode)
      else {
        throw MarketDataError.invalid(
          "Lokal abgemeldet; die serverseitige Abmeldung konnte nicht bestätigt werden.")
      }
    }
  }

  private func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
    if let transport { return try await transport(request) }
    return try await boundedResponse(for: request, session: session, limit: 65536)
  }

  private struct Tokens: Decodable {
    var accessToken: String
    var refreshToken: String?
    var expiresIn: Double?
    enum CodingKeys: String, CodingKey {
      case accessToken = "access_token"
      case refreshToken = "refresh_token"
      case expiresIn = "expires_in"
    }
  }
  private func tokenRequest(_ fields: [String: String]) async throws -> Tokens {
    var request = URLRequest(url: URL(string: PPOAuth.issuer + "/token")!)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.httpBody = PPOAuth.formBody(
      fields.merging(["client_id": PPOAuth.clientID]) { _, new in new })
    let (data, response) = try await send(request)
    try Task.checkCancellation()
    guard let response = response as? HTTPURLResponse, response.statusCode == 200,
      data.count < 65536,
      let tokens = try? JSONDecoder().decode(Tokens.self, from: data), !tokens.accessToken.isEmpty
    else {
      throw MarketDataError.invalid(
        "Der Kursdienst hat die Anmeldung nicht akzeptiert. Bitte erneut anmelden.")
    }
    return tokens
  }
}
