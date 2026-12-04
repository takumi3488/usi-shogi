import Foundation
import Testing
import USIEngine

private actor FrameLog {
  private var lines: [String] = []

  func append(_ direction: String, _ text: String) {
    lines.append("\(direction) \(text)")
  }

  func save() throws {
    let directory = URL(fileURLWithPath: "/Users/admin/orca/evidence/usi-shogi/feat-engine-remote")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try (lines.joined(separator: "\n") + "\n").write(
      to: directory.appending(path: "remote-e2e-log.txt"), atomically: true, encoding: .utf8)
  }
}

private actor FrameLoggingConnection: WebSocketConnection {
  private let base: any WebSocketConnection
  private let log: FrameLog

  init(base: any WebSocketConnection, log: FrameLog) {
    self.base = base
    self.log = log
  }

  func send(text: String) async throws {
    await log.append("client → server", text)
    try await base.send(text: text)
  }

  func receiveText() async throws -> String {
    let text = try await base.receiveText()
    await log.append("server → client", text)
    return text
  }

  func ping() async throws { try await base.ping() }
  func close() async { await base.close() }
}

@Test(
  .enabled(
    if: ProcessInfo.processInfo.environment["USI_JSON_API_URL"] != nil
      && ProcessInfo.processInfo.environment["USI_JSON_API_TOKEN"] != nil
  ))
func remoteEngineRealServerRoundTrip() async throws {
  let eventTimeout: UInt64 = 150_000_000_000
  let environment = ProcessInfo.processInfo.environment
  guard let urlText = environment["USI_JSON_API_URL"],
    let token = environment["USI_JSON_API_TOKEN"],
    let baseURL = URL(string: urlText)
  else {
    Issue.record("Remote server E2E environment is incomplete")
    return
  }

  let profiles = try await RemoteEngineDirectory().listEngines(baseURL: baseURL, token: token)
  guard let profile = profiles.first else {
    Issue.record("No remote engine profiles returned")
    return
  }
  let socketURL = try remoteSocketURL(profile: profile)
  let log = FrameLog()
  let connection = FrameLoggingConnection(
    base: URLSessionWebSocketConnection(url: socketURL, token: token), log: log)
  let client = RemoteEngineClient(connection: connection)
  let (recorder, collector) = collectRemoteEvents(from: client)
  defer { collector.cancel() }

  await client.prepare()
  _ = try await recorder.waitFor(timeoutNanoseconds: eventTimeout) {
    if case .ready = $0 { true } else { false }
  }
  await client.setOptions(["MultiPV": "3", "USI_Ponder": "true"])
  _ = try await recorder.waitFor(timeoutNanoseconds: eventTimeout) {
    if case .ready = $0 { true } else { false }
  }
  await client.newGame()
  let gameStarted = try await recorder.waitFor(timeoutNanoseconds: eventTimeout) {
    $0 == .gameStarted
  }
  #expect(gameStarted == .gameStarted)

  await client.go(
    EngineSearch(
      searchID: "analysis-first", position: .startPosition, moves: [], mode: .analysis, clock: nil))
  var candidates: Set<Int> = []
  while candidates.count < 3 {
    let event = try await recorder.waitFor(timeoutNanoseconds: eventTimeout) {
      if case .info(searchID: "analysis-first", let info) = $0, let multipv = info.multiPV,
        (1...3).contains(multipv)
      {
        true
      } else {
        false
      }
    }
    if case .info(_, let info) = event, let multipv = info.multiPV { candidates.insert(multipv) }
  }
  #expect(candidates == [1, 2, 3])

  await client.go(
    EngineSearch(
      searchID: "analysis-next", position: .startPosition, moves: ["7g7f"], mode: .analysis,
      clock: nil))
  let oldSearch = try await recorder.waitFor(timeoutNanoseconds: eventTimeout) {
    if case .bestMove(searchID: "analysis-first", _, _, stopped: true) = $0 { true } else { false }
  }
  #expect(oldSearch.isExpectedBestmove)

  await client.stop(searchID: "analysis-next")
  let changedPosition = try await recorder.waitFor(timeoutNanoseconds: eventTimeout) {
    if case .bestMove(searchID: "analysis-next", _, _, stopped: true) = $0 { true } else { false }
  }
  #expect(changedPosition.isExpectedBestmove)

  await client.go(
    EngineSearch(
      searchID: "normal-search", position: .startPosition, moves: [], mode: .normal,
      clock: USIClockSnapshot(btime: 60_000, wtime: 60_000, byoyomi: 1_000)))
  let normalResult = try await recorder.waitFor(timeoutNanoseconds: eventTimeout) {
    if case .bestMove(searchID: "normal-search", _, _, stopped: false) = $0 { true } else { false }
  }
  #expect(normalResult.isExpectedBestmove)

  await client.go(
    EngineSearch(
      searchID: "ponder-search", position: .startPosition, moves: ["7g7f"], mode: .ponder,
      clock: USIClockSnapshot(btime: 60_000, wtime: 60_000, byoyomi: 1_000)))
  await client.ponderHit(searchID: "ponder-search")
  let ponderResult = try await recorder.waitFor(timeoutNanoseconds: eventTimeout) {
    if case .bestMove(searchID: "ponder-search", _, _, stopped: false) = $0 { true } else { false }
  }
  #expect(ponderResult.isExpectedBestmove)

  await client.gameover(.draw)
  await client.quit()
  try await log.save()

  // The server allows one session, so this runs after the round trip instead of in parallel.
  // Over a real network, cancelling with pings in flight makes URLSession call some pong
  // handlers twice; before the fix this trapped on a double continuation resume.
  for _ in 0..<6 {
    let connection = URLSessionWebSocketConnection(url: socketURL, token: token)
    try await Task.sleep(for: .seconds(1))
    for _ in 0..<20 { Task { try? await connection.ping() } }
    try await Task.sleep(for: .milliseconds(5))
    await connection.close()
    // Late duplicate handlers fire shortly after cancellation.
    try await Task.sleep(for: .seconds(1))
  }
}

private func remoteSocketURL(profile: RemoteEngineProfile) throws -> URL {
  guard var components = URLComponents(url: profile.baseURL, resolvingAgainstBaseURL: false) else {
    throw RemoteEngineDirectoryError.insecureURL
  }
  if components.scheme == "http" { components.scheme = "ws" }
  if components.scheme == "https" { components.scheme = "wss" }
  let prefix = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
  components.path = "\(prefix)/v1/engine-sessions/\(profile.profileID)"
  guard let url = components.url else { throw RemoteEngineDirectoryError.insecureURL }
  return url
}

extension EngineClientEvent {
  fileprivate var isExpectedBestmove: Bool {
    if case .bestMove = self { true } else { false }
  }
}
