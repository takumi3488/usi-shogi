import Foundation
import Testing
import USIEngine

private final class RemoteURLProtocolStub: URLProtocol, @unchecked Sendable {
  private static let lock = NSLock()
  nonisolated(unsafe) private static var status = 200
  nonisolated(unsafe) private static var body = Data()
  nonisolated(unsafe) private static var authorization: String?

  static func configure(status: Int, body: Data = Data()) {
    lock.lock()
    self.status = status
    self.body = body
    authorization = nil
    lock.unlock()
  }

  static func lastAuthorization() -> String? {
    lock.lock()
    defer { lock.unlock() }
    return authorization
  }

  private static func response(for request: URLRequest) -> (Int, Data) {
    lock.lock()
    defer { lock.unlock() }
    authorization = request.value(forHTTPHeaderField: "Authorization")
    return (status, body)
  }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    let (status, body) = Self.response(for: request)
    if status < 0 {
      client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
      return
    }
    guard let url = request.url,
      let response = HTTPURLResponse(
        url: url, statusCode: status, httpVersion: nil, headerFields: nil)
    else {
      client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
      return
    }
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: body)
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}
}

@Test func remoteDirectoryListsProfilesWithBearerAndMapsServiceErrors() async throws {
  let configuration = URLSessionConfiguration.ephemeral
  configuration.protocolClasses = [RemoteURLProtocolStub.self]
  let session = URLSession(configuration: configuration)
  defer { session.invalidateAndCancel() }
  let directory = RemoteEngineDirectory(session: session)
  let baseURL = URL(string: "https://example.test")!

  RemoteURLProtocolStub.configure(
    status: 200,
    body: Data(#"{"engines":[{"id":"material","name":"Material engine"}]}"#.utf8)
  )
  let profiles = try await directory.listEngines(baseURL: baseURL, token: "test-token")
  #expect(
    profiles == [
      RemoteEngineProfile(profileID: "material", displayName: "Material engine", baseURL: baseURL)
    ])
  #expect(RemoteURLProtocolStub.lastAuthorization() == "Bearer test-token")

  for (status, expected) in [
    (401, RemoteEngineDirectoryError.unauthorized),
    (404, .notFound),
    (503, .unavailable),
  ] {
    RemoteURLProtocolStub.configure(status: status)
    do {
      _ = try await directory.listEngines(baseURL: baseURL, token: "test-token")
      Issue.record("Expected HTTP \(status) to fail")
    } catch let error as RemoteEngineDirectoryError {
      #expect(error == expected)
      #expect(error.localizedDescription.contains("リモートエンジン"))
    }
  }

  RemoteURLProtocolStub.configure(status: -1)
  do {
    _ = try await directory.listEngines(baseURL: baseURL, token: "test-token")
    Issue.record("Expected network error")
  } catch let error as RemoteEngineDirectoryError {
    #expect(error == .network)
    #expect(error.localizedDescription.contains("ネットワーク"))
  }
}
