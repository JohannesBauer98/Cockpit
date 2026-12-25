import CFNetwork
import Darwin
import Foundation
@preconcurrency import Network

private enum PublicQuoteProxyError: Error {
  case denied, resolution
}

private func publicQuoteDestinationError() -> MarketDataError {
  MarketDataError.invalid(
    "Lokale oder nicht öffentliche Netzwerkadressen sind als Kursquelle nicht zugelassen.")
}

private func matchesNetwork(_ bytes: [UInt8], _ prefix: [UInt8], bits: Int) -> Bool {
  guard bits <= bytes.count * 8, prefix.count * 8 >= bits else { return false }
  let complete = bits / 8
  guard bytes.prefix(complete).elementsEqual(prefix.prefix(complete)) else { return false }
  let remaining = bits % 8
  guard remaining > 0 else { return true }
  let mask = UInt8(truncatingIfNeeded: 0xff << (8 - remaining))
  return bytes[complete] & mask == prefix[complete] & mask
}

private let blockedQuoteIPv4Networks: [([UInt8], Int)] = [
  ([0], 8), ([10], 8), ([100, 64], 10), ([127], 8), ([169, 254], 16),
  ([172, 16], 12), ([192, 0, 0], 24), ([192, 0, 2], 24), ([192, 31, 196], 24),
  ([192, 52, 193], 24), ([192, 88, 99], 24), ([192, 168], 16),
  ([192, 175, 48], 24), ([198, 18], 15), ([198, 51, 100], 24),
  ([203, 0, 113], 24), ([224], 4), ([240], 4),
]

private func publicQuoteIPv4AddressIsAllowed(_ bytes: [UInt8]) -> Bool {
  bytes.count == 4
    && !blockedQuoteIPv4Networks.contains { matchesNetwork(bytes, $0.0, bits: $0.1) }
}

private func publicQuoteIPv6AddressIsAllowed(_ bytes: [UInt8]) -> Bool {
  guard bytes.count == 16 else { return false }
  if matchesNetwork(bytes, [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff], bits: 96) {
    return publicQuoteIPv4AddressIsAllowed(Array(bytes.suffix(4)))
  }
  // The well-known NAT64 prefix embeds the effective IPv4 destination.
  if matchesNetwork(bytes, [0x00, 0x64, 0xff, 0x9b, 0, 0, 0, 0, 0, 0, 0, 0], bits: 96) {
    return publicQuoteIPv4AddressIsAllowed(Array(bytes.suffix(4)))
  }
  // Current globally routable unicast space is 2000::/3. Exclude its special-purpose ranges.
  guard matchesNetwork(bytes, [0x20], bits: 3) else { return false }
  return ![
    ([0x20, 0x01, 0x00] as [UInt8], 23),  // IETF protocol assignments and documentation.
    ([0x20, 0x01, 0x0d, 0xb8] as [UInt8], 32),  // Documentation.
    ([0x20, 0x02] as [UInt8], 16),  // Deprecated 6to4.
    ([0x3f, 0xfe] as [UInt8], 16),  // Deprecated 6bone.
    ([0x3f, 0xff, 0x00] as [UInt8], 20),  // Documentation.
  ].contains { matchesNetwork(bytes, $0.0, bits: $0.1) }
}

private func parsedQuoteIPAddress(_ text: String) -> (NWEndpoint.Host, [UInt8])? {
  let value = text.hasPrefix("[") && text.hasSuffix("]")
    ? String(text.dropFirst().dropLast()) : text
  if let address = IPv4Address(value) {
    return (.ipv4(address), Array(address.rawValue))
  }
  if let address = IPv6Address(value) {
    return (.ipv6(address), Array(address.rawValue))
  }
  return nil
}

package func publicQuoteAddressIsAllowed(_ text: String) -> Bool {
  guard let (_, bytes) = parsedQuoteIPAddress(text) else { return false }
  switch bytes.count {
  case 4: return publicQuoteIPv4AddressIsAllowed(bytes)
  case 16: return publicQuoteIPv6AddressIsAllowed(bytes)
  default: return false
  }
}

package func publicQuoteResolvedAddressesAreAllowed(_ addresses: [String]) -> Bool {
  !addresses.isEmpty && addresses.allSatisfy(publicQuoteAddressIsAllowed)
}

private func normalizedQuoteHost(_ host: String) -> String {
  var result = host.lowercased()
  while result.last == "." { result.removeLast() }
  return result
}

private func normalizedQuoteHost(_ url: URL) -> String? {
  URLComponents(url: url, resolvingAgainstBaseURL: false)?.host.map(normalizedQuoteHost)
}

func validatedPublicQuoteURL(_ text: String) throws -> URL {
  guard let components = URLComponents(string: text),
    components.scheme?.lowercased() == "https", components.user == nil,
    components.password == nil, let host = components.host, !host.isEmpty,
    !host.utf8.contains(0), let url = components.url
  else {
    throw MarketDataError.invalid(
      "Die HTML-Kursquelle benötigt eine öffentliche HTTPS-Adresse ohne eingebettete Zugangsdaten.")
  }
  let normalized = normalizedQuoteHost(host)
  guard !normalized.isEmpty, normalized != "localhost", !normalized.hasSuffix(".local"),
    !normalized.hasSuffix(".localhost")
  else { throw publicQuoteDestinationError() }
  if parsedQuoteIPAddress(normalized) != nil && !publicQuoteAddressIsAllowed(normalized) {
    throw publicQuoteDestinationError()
  }
  return url
}

private func numericQuoteAddress(_ info: UnsafeMutablePointer<addrinfo>) -> String? {
  guard let socketAddress = info.pointee.ai_addr else { return nil }
  switch Int32(socketAddress.pointee.sa_family) {
  case AF_INET:
    var address = UnsafeRawPointer(socketAddress).assumingMemoryBound(to: sockaddr_in.self)
      .pointee.sin_addr
    var characters = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
    let result = withUnsafePointer(to: &address) { pointer in
      characters.withUnsafeMutableBufferPointer {
        inet_ntop(AF_INET, UnsafeRawPointer(pointer), $0.baseAddress, socklen_t($0.count))
      }
    }
    return result.map { _ in String(cString: characters) }
  case AF_INET6:
    var address = UnsafeRawPointer(socketAddress).assumingMemoryBound(to: sockaddr_in6.self)
      .pointee.sin6_addr
    var characters = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
    let result = withUnsafePointer(to: &address) { pointer in
      characters.withUnsafeMutableBufferPointer {
        inet_ntop(AF_INET6, UnsafeRawPointer(pointer), $0.baseAddress, socklen_t($0.count))
      }
    }
    return result.map { _ in String(cString: characters) }
  default: return nil
  }
}

private func resolvedPublicQuoteAddresses(_ host: String) throws -> [NWEndpoint.Host] {
  if let parsed = parsedQuoteIPAddress(host) {
    guard publicQuoteAddressIsAllowed(host) else { throw PublicQuoteProxyError.denied }
    return [parsed.0]
  }
  var hints = addrinfo()
  hints.ai_flags = AI_ADDRCONFIG
  hints.ai_family = AF_UNSPEC
  hints.ai_socktype = SOCK_STREAM
  hints.ai_protocol = IPPROTO_TCP
  var first: UnsafeMutablePointer<addrinfo>?
  guard getaddrinfo(host, nil, &hints, &first) == 0, let first else {
    throw PublicQuoteProxyError.resolution
  }
  defer { freeaddrinfo(first) }
  var texts: [String] = []
  var current: UnsafeMutablePointer<addrinfo>? = first
  while let info = current {
    guard let text = numericQuoteAddress(info) else { throw PublicQuoteProxyError.resolution }
    if !texts.contains(text) { texts.append(text) }
    current = info.pointee.ai_next
  }
  guard publicQuoteResolvedAddressesAreAllowed(texts) else {
    throw PublicQuoteProxyError.denied
  }
  return try texts.map {
    guard let address = parsedQuoteIPAddress($0)?.0 else { throw PublicQuoteProxyError.resolution }
    return address
  }
}

private struct PublicQuoteProxyTarget {
  let host: String
  let port: NWEndpoint.Port
  let remaining: Data
}

private func publicQuoteProxyTarget(_ data: Data, allowedHost: String) -> PublicQuoteProxyTarget? {
  let separator = Data("\r\n\r\n".utf8)
  guard let boundary = data.range(of: separator), boundary.lowerBound <= 16 * 1024,
    let header = String(data: data[..<boundary.lowerBound], encoding: .isoLatin1),
    let line = header.components(separatedBy: "\r\n").first
  else { return nil }
  let fields = line.split(separator: " ", omittingEmptySubsequences: true)
  guard fields.count == 3, fields[0] == "CONNECT", fields[2].hasPrefix("HTTP/1."),
    let components = URLComponents(string: "https://" + String(fields[1])),
    let host = components.host, normalizedQuoteHost(host) == allowedHost,
    components.path.isEmpty, components.query == nil, components.fragment == nil,
    let rawPort = components.port, let portValue = UInt16(exactly: rawPort),
    let port = NWEndpoint.Port(rawValue: portValue)
  else { return nil }
  return PublicQuoteProxyTarget(
    host: normalizedQuoteHost(host), port: port, remaining: Data(data[boundary.upperBound...]))
}

private final class PublicQuoteTunnel: @unchecked Sendable {
  private enum Phase { case request, connecting, relaying, closed }

  private let inbound: NWConnection
  private let allowedHost: String
  private let queue = DispatchQueue(label: "de.johannes.cockpit.public-quote-tunnel")
  private let policyRejected: @Sendable () -> Void
  private let finished: @Sendable () -> Void
  private var phase = Phase.request
  private var outbound: NWConnection?
  private var candidates: [NWEndpoint.Host] = []
  private var target: PublicQuoteProxyTarget?

  init(
    inbound: NWConnection, allowedHost: String,
    policyRejected: @escaping @Sendable () -> Void,
    finished: @escaping @Sendable () -> Void
  ) {
    self.inbound = inbound
    self.allowedHost = allowedHost
    self.policyRejected = policyRejected
    self.finished = finished
  }

  func start() {
    inbound.stateUpdateHandler = { [weak self] state in
      guard let self else { return }
      if case .failed = state { self.close() }
      if case .cancelled = state { self.close() }
    }
    inbound.start(queue: queue)
    receiveRequest(Data())
  }

  func cancel() { queue.async { [weak self] in self?.close() } }

  private func receiveRequest(_ received: Data) {
    inbound.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) {
      [weak self] chunk, _, complete, error in
      guard let self, self.phase == .request else { return }
      var data = received
      if let chunk { data.append(chunk) }
      guard data.count <= 16 * 1024 + 4, error == nil else {
        self.reject(policy: true)
        return
      }
      guard let target = publicQuoteProxyTarget(data, allowedHost: self.allowedHost) else {
        if complete || data.range(of: Data("\r\n\r\n".utf8)) != nil {
          self.reject(policy: true)
        } else {
          self.receiveRequest(data)
        }
        return
      }
      self.phase = .connecting
      self.target = target
      do {
        self.candidates = try resolvedPublicQuoteAddresses(target.host)
        self.connectNext()
      } catch PublicQuoteProxyError.denied {
        self.reject(policy: true)
      } catch {
        self.reject(policy: false)
      }
    }
  }

  private func connectNext() {
    guard phase == .connecting, let target else { return }
    guard !candidates.isEmpty else {
      reject(policy: false)
      return
    }
    let connection = NWConnection(host: candidates.removeFirst(), port: target.port, using: .tcp)
    outbound = connection
    connection.stateUpdateHandler = { [weak self, weak connection] state in
      guard let self, let connection, self.phase == .connecting,
        self.outbound === connection else { return }
      switch state {
      case .ready: self.openTunnel(connection)
      case .failed, .cancelled:
        connection.cancel()
        self.outbound = nil
        self.connectNext()
      default: break
      }
    }
    connection.start(queue: queue)
  }

  private func openTunnel(_ connection: NWConnection) {
    guard let target else {
      close()
      return
    }
    phase = .relaying
    let response = Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8)
    inbound.send(content: response, completion: .contentProcessed { [weak self] error in
      guard let self, self.phase == .relaying, error == nil else {
        self?.close()
        return
      }
      self.sendInitial(target.remaining, to: connection)
    })
  }

  private func sendInitial(_ data: Data, to connection: NWConnection) {
    guard !data.isEmpty else {
      relay()
      return
    }
    connection.send(content: data, completion: .contentProcessed { [weak self] error in
      guard let self, self.phase == .relaying, error == nil else {
        self?.close()
        return
      }
      self.relay()
    })
  }

  private func relay() {
    guard phase == .relaying, let outbound else { return }
    pump(inbound, to: outbound)
    pump(outbound, to: inbound)
  }

  private func pump(_ source: NWConnection, to destination: NWConnection) {
    source.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) {
      [weak self, weak source, weak destination] data, _, complete, error in
      guard let self, let source, let destination, self.phase == .relaying else { return }
      guard error == nil else {
        self.close()
        return
      }
      if let data, !data.isEmpty {
        destination.send(content: data, completion: .contentProcessed { [weak self] sendError in
          guard let self, self.phase == .relaying, sendError == nil, !complete else {
            self?.close()
            return
          }
          self.pump(source, to: destination)
        })
      } else if complete {
        self.close()
      } else {
        self.pump(source, to: destination)
      }
    }
  }

  private func reject(policy: Bool) {
    guard phase != .closed else { return }
    if policy { policyRejected() }
    phase = .closed
    outbound?.cancel()
    let response = Data("HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
    inbound.send(content: response, completion: .contentProcessed { [weak self] _ in
      self?.finishClose()
    })
  }

  private func close() {
    guard phase != .closed else { return }
    phase = .closed
    finishClose()
  }

  private func finishClose() {
    inbound.cancel()
    outbound?.cancel()
    outbound = nil
    finished()
  }
}

private final class PublicQuoteProxy: @unchecked Sendable {
  private let listener: NWListener
  private let allowedHost: String
  private let queue = DispatchQueue(label: "de.johannes.cockpit.public-quote-proxy")
  private let rejectionLock = NSLock()
  private var rejected = false
  private var startContinuation: CheckedContinuation<UInt16, Error>?
  private var tunnels: [UUID: PublicQuoteTunnel] = [:]

  init(allowedHost: String) throws {
    self.allowedHost = allowedHost
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(
      host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: 0)!)
    listener = try NWListener(using: parameters)
  }

  var rejectedDestination: Bool {
    rejectionLock.lock()
    defer { rejectionLock.unlock() }
    return rejected
  }

  func start() async throws -> UInt16 {
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        startContinuation = continuation
        listener.stateUpdateHandler = { [weak self] state in self?.listenerState(state) }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.start(queue: queue)
      }
    } onCancel: {
      stop()
    }
  }

  func stop() { queue.async { [weak self] in self?.stopOnQueue() } }

  private func markRejected() {
    rejectionLock.lock()
    rejected = true
    rejectionLock.unlock()
  }

  private func listenerState(_ state: NWListener.State) {
    switch state {
    case .ready:
      guard let port = listener.port?.rawValue else {
        failStart(PublicQuoteProxyError.resolution)
        return
      }
      startContinuation?.resume(returning: port)
      startContinuation = nil
    case .failed(let error): failStart(error)
    case .cancelled: failStart(CancellationError())
    default: break
    }
  }

  private func failStart(_ error: Error) {
    startContinuation?.resume(throwing: error)
    startContinuation = nil
    stopOnQueue()
  }

  private func accept(_ connection: NWConnection) {
    guard tunnels.count < 8 else {
      connection.cancel()
      return
    }
    let identifier = UUID()
    let tunnel = PublicQuoteTunnel(
      inbound: connection, allowedHost: allowedHost,
      policyRejected: { [weak self] in self?.markRejected() },
      finished: { [weak self] in
        self?.queue.async { [weak self] in self?.tunnels.removeValue(forKey: identifier) }
      })
    tunnels[identifier] = tunnel
    tunnel.start()
  }

  private func stopOnQueue() {
    listener.cancel()
    for tunnel in tunnels.values { tunnel.cancel() }
    tunnels.removeAll()
  }
}

private final class QuoteRedirectPolicy: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    guard let originalURL = task.originalRequest?.url,
      let originalHost = normalizedQuoteHost(originalURL),
      let redirected = request.url.flatMap({ try? validatedPublicQuoteURL($0.absoluteString) }),
      normalizedQuoteHost(redirected) == originalHost
    else {
      completionHandler(nil)
      return
    }
    completionHandler(request)
  }
}

private func publicQuoteSessionConfiguration(proxyPort: UInt16) throws -> URLSessionConfiguration {
  let configuration = URLSessionConfiguration.ephemeral
  #if os(iOS)
  // CFNetwork's HTTPS dictionary keys are unavailable on iOS. Never fall
  // back to a direct connection if the validating loopback proxy fails.
  guard let port = NWEndpoint.Port(rawValue: proxyPort) else { throw PublicQuoteProxyError.resolution }
  var proxy = ProxyConfiguration(httpCONNECTProxy: .hostPort(host: .ipv4(.loopback), port: port))
  proxy.allowFailover = false
  configuration.proxyConfigurations = [proxy]
  #else
  let proxy: [AnyHashable: Any] = [
    kCFNetworkProxiesHTTPEnable as String: true,
    kCFNetworkProxiesHTTPProxy as String: "127.0.0.1",
    kCFNetworkProxiesHTTPPort as String: Int(proxyPort),
    kCFNetworkProxiesHTTPSEnable as String: true,
    kCFNetworkProxiesHTTPSProxy as String: "127.0.0.1",
    kCFNetworkProxiesHTTPSPort as String: Int(proxyPort),
    kCFNetworkProxiesExcludeSimpleHostnames as String: false,
    kCFNetworkProxiesExceptionsList as String: [String](),
  ]
  configuration.connectionProxyDictionary = proxy
  #endif
  configuration.httpCookieStorage = nil
  configuration.httpShouldSetCookies = false
  return configuration
}

func downloadPublicQuoteDocument(_ text: String) async throws -> Data {
  let url = try validatedPublicQuoteURL(text)
  guard let host = normalizedQuoteHost(url) else {
    throw MarketDataError.invalid(
      "Die HTML-Kursquelle benötigt eine öffentliche HTTPS-Adresse ohne eingebettete Zugangsdaten.")
  }
  let proxy = try PublicQuoteProxy(allowedHost: host)
  let proxyPort = try await proxy.start()
  defer { proxy.stop() }
  let session = URLSession(
    configuration: try publicQuoteSessionConfiguration(proxyPort: proxyPort),
    delegate: QuoteRedirectPolicy(), delegateQueue: nil)
  defer { session.invalidateAndCancel() }
  var request = URLRequest(url: url)
  request.timeoutInterval = 35
  do {
    let (data, response) = try await boundedResponse(
      for: request, session: session, limit: 20 * 1024 * 1024)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw MarketDataError.invalid("Die HTML-Kursquelle ist nicht erreichbar.")
    }
    return data
  } catch {
    if Task.isCancelled { throw CancellationError() }
    if proxy.rejectedDestination { throw publicQuoteDestinationError() }
    throw error
  }
}
