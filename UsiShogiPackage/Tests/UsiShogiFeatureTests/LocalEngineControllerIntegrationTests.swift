#if os(macOS)
  import Foundation
  import ShogiCore
  import Testing
  import USIEngine
  @testable import UsiShogiFeature

  @Test(
    .enabled(
      if: ProcessInfo.processInfo.environment["USI_ENGINE_PATH"] != nil,
      "Set USI_ENGINE_PATH to run the local YaneuraOu controller test"))
  @MainActor func localEngineGameAndAnalysisE2E() async throws {
    guard let path = ProcessInfo.processInfo.environment["USI_ENGINE_PATH"] else { return }
    let executable = URL(fileURLWithPath: path).standardizedFileURL
    let evidence = URL(fileURLWithPath: "/Users/admin/orca/evidence/usi-shogi/feat-engine-local")
    try FileManager.default.createDirectory(at: evidence, withIntermediateDirectories: true)

    let gameTransport = try RecordingUSITransport(executableURL: executable)
    let gameTranscriptURL = evidence.appending(path: "game-usi-transcript.txt")
    let gameClient = LocalEngineClient(transport: gameTransport)
    await gameClient.setOptions(["MultiPV": "3"])
    let game = GameController(client: gameClient, timerInterval: nil)
    await game.start(
      engineSide: .gote,
      timeControl: TimeControl(mainMilliseconds: 5_000, byoyomiMilliseconds: 1_000))
    try await waitUntil { game.status == .playing }
    #expect(await game.submitHumanMove(try Move(usi: "7g7f")) == .accepted(game.game!.current))
    try await waitUntil { game.game?.position.ply == 2 }
    let analysisNode = game.game!.current
    #expect(await game.resign())
    guard let finalRecord = game.game?.record else { throw IntegrationTestError.noGameRecord }
    try Data(KIFFormat.write(finalRecord).utf8)
      .write(to: evidence.appending(path: "game.kifu"), options: .atomic)
    await gameClient.quit()
    try gameTransport.writeTranscript(to: gameTranscriptURL)

    let analysisTransport = try RecordingUSITransport(executableURL: executable)
    let analysisTranscriptURL = evidence.appending(path: "analysis-usi-transcript.txt")
    let analysisClient = LocalEngineClient(transport: analysisTransport)
    await analysisClient.setOptions(["MultiPV": "3"])
    let analysis = AnalysisController(client: analysisClient)
    await analysis.analyze(record: finalRecord, node: GameRecord.rootID)
    try await waitUntil { analysis.candidates.count >= 3 }
    await analysis.analyze(record: finalRecord, node: analysisNode)
    try await waitUntil { analysis.analyzedNode == analysisNode && analysis.candidates.count >= 3 }
    #expect(analysis.candidates.map(\.multipv).prefix(3).elementsEqual([1, 2, 3]))
    await analysis.stop()
    await analysisClient.quit()
    try analysisTransport.writeTranscript(to: analysisTranscriptURL)
    let gameTranscript = try String(contentsOf: gameTranscriptURL, encoding: .utf8)
    let analysisTranscript = try String(contentsOf: analysisTranscriptURL, encoding: .utf8)
    try Data(
      ("=== game ===\n" + gameTranscript + "\n=== analysis ===\n" + analysisTranscript).utf8
    ).write(to: evidence.appending(path: "usi-transcript.txt"), options: .atomic)
  }

  private final class RecordingUSITransport: USITransport, @unchecked Sendable {
    let lines: AsyncStream<String>
    let diagnostics: AsyncStream<String>
    let termination: AsyncStream<Int32>

    private let lineContinuation: AsyncStream<String>.Continuation
    private let diagnosticContinuation: AsyncStream<String>.Continuation
    private let terminationContinuation: AsyncStream<Int32>.Continuation
    private let process: ProcessTransport
    private let lock = NSLock()
    private var transcript: [String] = []

    init(executableURL: URL) throws {
      process = try ProcessTransport(
        executableURL: executableURL, currentDirectoryURL: executableURL.deletingLastPathComponent()
      )
      let linePair = AsyncStream<String>.makeStream()
      let diagnosticPair = AsyncStream<String>.makeStream()
      let terminationPair = AsyncStream<Int32>.makeStream()
      lines = linePair.stream
      diagnostics = diagnosticPair.stream
      termination = terminationPair.stream
      lineContinuation = linePair.continuation
      diagnosticContinuation = diagnosticPair.continuation
      terminationContinuation = terminationPair.continuation
      Task {
        for await line in process.lines {
          record("IN \(line)")
          lineContinuation.yield(line)
        }
        lineContinuation.finish()
      }
      Task {
        for await diagnostic in process.diagnostics {
          record("ERR \(diagnostic)")
          diagnosticContinuation.yield(diagnostic)
        }
        diagnosticContinuation.finish()
      }
      Task {
        for await status in process.termination {
          record("EXIT \(status)")
          terminationContinuation.yield(status)
        }
        terminationContinuation.finish()
      }
    }

    func send(_ line: String) async throws {
      record("OUT \(line)")
      try await process.send(line)
    }

    func terminate(after gracePeriod: Duration) async {
      await process.terminate(after: gracePeriod)
    }

    func writeTranscript(to url: URL) throws {
      let text = lock.withLock { transcript.joined(separator: "\n") + "\n" }
      try Data(text.utf8).write(to: url, options: .atomic)
    }

    private func record(_ line: String) {
      lock.withLock { transcript.append(line) }
    }
  }

  @MainActor private func waitUntil(
    timeout: Duration = .seconds(45), condition: @MainActor () -> Bool
  ) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now + timeout
    while clock.now < deadline {
      if condition() { return }
      try await Task.sleep(for: .milliseconds(20))
    }
    throw IntegrationTestError.timedOut
  }

  private enum IntegrationTestError: Error {
    case noGameRecord
    case timedOut
  }
#endif
