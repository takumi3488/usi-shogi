import Foundation

public struct RemoteEngineProfile: Sendable, Equatable, Identifiable {
  public var id: String { profileID }
  public let profileID: String
  public let displayName: String
  public let baseURL: URL

  public init(profileID: String, displayName: String, baseURL: URL) {
    self.profileID = profileID
    self.displayName = displayName
    self.baseURL = baseURL
  }
}

public enum RemoteEngineDirectoryError: Error, Sendable, Equatable, LocalizedError {
  case unauthorized
  case notFound
  case unavailable
  case network
  case invalidResponse
  case unexpectedStatus(Int)
  case insecureURL

  public var errorDescription: String? {
    switch self {
    case .unauthorized: "認証に失敗しました。リモートエンジンのトークンを確認してください。"
    case .notFound: "リモートエンジンが見つかりません。"
    case .unavailable: "リモートエンジンが混み合っています。しばらくしてから再試行してください。"
    case .network: "リモートエンジンに接続できませんでした。ネットワークを確認してください。"
    case .invalidResponse: "リモートエンジンから正しい応答を受け取れませんでした。"
    case .unexpectedStatus: "リモートエンジンから予期しない応答を受け取りました。"
    case .insecureURL: "リモートエンジンには安全な接続が必要です。"
    }
  }
}

public struct RemoteEngineDirectory: Sendable {
  private let session: URLSession

  public init(session: URLSession = .shared) {
    self.session = session
  }

  public func listEngines(baseURL: URL, token: String) async throws -> [RemoteEngineProfile] {
    let url: URL
    do {
      url = try RemoteEndpoint.url(baseURL: baseURL, path: "/v1/engines", websocket: false)
    } catch {
      throw RemoteEngineDirectoryError.insecureURL
    }

    var request = URLRequest(url: url)
    request.httpMethod = "GET"
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await session.data(for: request)
    } catch {
      throw RemoteEngineDirectoryError.network
    }
    guard let response = response as? HTTPURLResponse else {
      throw RemoteEngineDirectoryError.invalidResponse
    }
    switch response.statusCode {
    case 200: break
    case 401: throw RemoteEngineDirectoryError.unauthorized
    case 404: throw RemoteEngineDirectoryError.notFound
    case 503: throw RemoteEngineDirectoryError.unavailable
    default: throw RemoteEngineDirectoryError.unexpectedStatus(response.statusCode)
    }

    guard
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let engines = object["engines"] as? [[String: Any]]
    else {
      throw RemoteEngineDirectoryError.invalidResponse
    }
    return try engines.map { engine in
      guard let id = engine["id"] as? String, let name = engine["name"] as? String else {
        throw RemoteEngineDirectoryError.invalidResponse
      }
      return RemoteEngineProfile(profileID: id, displayName: name, baseURL: baseURL)
    }
  }
}

enum RemoteEndpoint {
  static func url(baseURL: URL, path: String, websocket: Bool) throws -> URL {
    guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
      let scheme = components.scheme?.lowercased(), let host = components.host,
      isSecure(scheme: scheme) || (isPlain(scheme: scheme) && isLoopback(host))
    else {
      throw RemoteEngineDirectoryError.insecureURL
    }

    if websocket {
      if scheme == "https" { components.scheme = "wss" }
      if scheme == "http" { components.scheme = "ws" }
    } else {
      if scheme == "wss" { components.scheme = "https" }
      if scheme == "ws" { components.scheme = "http" }
    }
    let prefix =
      components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
    components.path = prefix + path
    guard let url = components.url else { throw RemoteEngineDirectoryError.insecureURL }
    return url
  }

  static func websocketURL(profile: RemoteEngineProfile) throws -> URL {
    let id = profile.profileID
    guard !id.isEmpty, id.count <= 64,
      id.unicodeScalars.allSatisfy({
        (48...57).contains($0.value) || (65...90).contains($0.value)
          || (97...122).contains($0.value) || $0 == "_" || $0 == "-"
      })
    else {
      throw RemoteEngineDirectoryError.invalidResponse
    }
    return try url(
      baseURL: profile.baseURL,
      path: "/v1/engine-sessions/\(id)",
      websocket: true
    )
  }

  private static func isSecure(scheme: String) -> Bool {
    scheme == "https" || scheme == "wss"
  }

  private static func isPlain(scheme: String) -> Bool {
    scheme == "http" || scheme == "ws"
  }

  private static func isLoopback(_ host: String) -> Bool {
    if host.lowercased() == "localhost" || host.lowercased().hasSuffix(".localhost")
      || host == "::1"
    {
      return true
    }
    let octets = host.split(separator: ".")
    guard octets.count == 4, let first = UInt8(octets[0]) else { return false }
    return first == 127 && octets.dropFirst().allSatisfy { UInt8($0) != nil }
  }
}
