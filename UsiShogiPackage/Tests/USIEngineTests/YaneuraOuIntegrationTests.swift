#if os(macOS)
  import Foundation
  import Testing
  import USIEngine

  @Test(
    .enabled(
      if: ProcessInfo.processInfo.environment["USI_ENGINE_PATH"] != nil,
      "Set USI_ENGINE_PATH to run the external-engine test"))
  func yaneuraOuUSIEndToEnd() async throws {
    guard let executablePath = ProcessInfo.processInfo.environment["USI_ENGINE_PATH"] else {
      return
    }
    let executable = URL(fileURLWithPath: executablePath)
    let transport = try ProcessTransport(
      executableURL: executable,
      currentDirectoryURL: executable.deletingLastPathComponent()
    )
    let recorder = EngineTranscriptReader(events: transport.events)
    let evidence = URL(
      fileURLWithPath: "/Users/admin/orca/evidence/usi-shogi/feat-mac-usi-engine/usi-log.txt")
    try FileManager.default.createDirectory(
      at: evidence.deletingLastPathComponent(), withIntermediateDirectories: true
    )
    do {
      try await recorder.send("usi", through: transport)
      _ = try await recorder.waitForLine { $0 == "usiok" }
      let options = recorder.declaredOptions
      let optionNames = Set(options.map(\.name))
      for expected in ["USI_Hash", "USI_Ponder", "Threads", "MultiPV"] {
        #expect(optionNames.contains(expected), "YaneuraOu did not declare \(expected)")
      }
      guard let hashOption = options.first(where: { $0.name == "USI_Hash" }) else {
        Issue.record("USI_Hash was not declared")
        return
      }
      let defaultHash = Int(hashOption.defaultValue ?? "16") ?? 16
      let minHash = hashOption.minimum ?? 1
      let maxHash = hashOption.maximum ?? max(1024, defaultHash + 1)
      var hash = min(maxHash, max(minHash, defaultHash + 1))
      if hash == defaultHash { hash = max(minHash, defaultHash - 1) }
      #expect(hash != defaultHash)
      try await recorder.send("setoption name USI_Hash value \(hash)", through: transport)
      try await recorder.send("setoption name USI_Ponder value true", through: transport)
      try await recorder.send("isready", through: transport)
      _ = try await recorder.waitForLine { $0 == "readyok" }
      try await recorder.send("usinewgame", through: transport)

      var moves: [String] = []
      let first = try await searchMove(moves: moves, recorder: recorder, transport: transport)
      moves.append(first.move)
      let predicted = first.ponder ?? "3c3d"
      let ponderPosition = USIPosition(base: .startPosition, moves: moves + [predicted]).command
      try await recorder.send(ponderPosition, through: transport)
      try await recorder.send("go ponder", through: transport)
      try await recorder.send("ponderhit", through: transport)
      let hitResult = try await waitForBestMove(recorder)
      moves.append(predicted)
      moves.append(hitResult.move)
      let hitReply =
        ["4c4d", "6c6d", "2c2d", "8c8d", "5c5d"].first { !moves.contains($0) } ?? "4c4d"
      moves.append(hitReply)

      let third = try await searchMove(moves: moves, recorder: recorder, transport: transport)
      moves.append(third.move)
      let missedPrediction = third.ponder ?? "3c3d"
      try await recorder.send(
        USIPosition(base: .startPosition, moves: moves + [missedPrediction]).command,
        through: transport
      )
      try await recorder.send("go ponder", through: transport)
      try await recorder.send("stop", through: transport)
      _ = try await waitForBestMove(recorder)
      let actualMove =
        ["4c4d", "6c6d", "2c2d", "8c8d", "5c5d"].first {
          !moves.contains($0) && $0 != missedPrediction
        } ?? "4c4d"
      moves.append(actualMove)
      _ = try await searchMove(moves: moves, recorder: recorder, transport: transport)

      try await recorder.send("gameover draw", through: transport)
      try await recorder.send("setoption name MultiPV value 3", through: transport)
      try await recorder.send("isready", through: transport)
      _ = try await recorder.waitForLine { $0 == "readyok" }
      try await recorder.send("usinewgame", through: transport)

      try await recorder.send(
        USIPosition(base: .startPosition, moves: moves).command, through: transport)
      try await recorder.send("go infinite", through: transport)
      _ = try await recorder.waitForLine { $0.hasPrefix("info ") && $0.contains("multipv 3") }
      try await recorder.send("stop", through: transport)
      _ = try await waitForBestMove(recorder)

      try await recorder.send(
        USIPosition(base: .startPosition, moves: ["7g7f"]).command, through: transport)
      try await recorder.send("go infinite", through: transport)
      _ = try await recorder.waitForLine { $0.hasPrefix("info ") }
      try await recorder.send("stop", through: transport)
      _ = try await waitForBestMove(recorder)
      try await recorder.send("quit", through: transport)
      await transport.terminate(after: .seconds(2))
      try recorder.writeTranscript(to: evidence)
    } catch {
      try? recorder.writeTranscript(to: evidence)
      throw error
    }
  }

  private struct SearchResult {
    let move: String
    let ponder: String?
  }

  private func searchMove(
    moves: [String],
    recorder: EngineTranscriptReader,
    transport: ProcessTransport
  ) async throws -> SearchResult {
    try await recorder.send(
      USIPosition(base: .startPosition, moves: moves).command, through: transport)
    try await recorder.send("go btime 30000 wtime 30000 byoyomi 1000", through: transport)
    return try await waitForBestMove(recorder)
  }

  private func waitForBestMove(_ recorder: EngineTranscriptReader) async throws -> SearchResult {
    let line = try await recorder.waitForLine { $0.hasPrefix("bestmove ") }
    guard case .bestMove(.move(let move), let ponder)? = USIProtocol.parse(line) else {
      throw IntegrationError.engineDidNotReturnMove(line)
    }
    return SearchResult(move: move, ponder: ponder)
  }

  private final class EngineTranscriptReader: @unchecked Sendable {
    private var iterator: AsyncStream<USITransportEvent>.Iterator
    private var transcript: [String] = []
    private var options: [USIOption] = []

    var declaredOptions: [USIOption] { options }

    init(events: AsyncStream<USITransportEvent>) {
      iterator = events.makeAsyncIterator()
    }

    func send(_ line: String, through transport: ProcessTransport) async throws {
      transcript.append("\(timestamp()) GUI> \(line)")
      try await transport.send(line)
    }

    func waitForLine(where predicate: @Sendable (String) -> Bool) async throws -> String {
      while let event = await iterator.next() {
        switch event {
        case .line(let line):
          transcript.append("\(timestamp()) ENGINE< \(line)")
          if let message = USIProtocol.parse(line), case .option(let option) = message {
            options.append(option)
          }
          if predicate(line) { return line }
        case .diagnostic(let diagnostic):
          transcript.append("\(timestamp()) STDERR! \(diagnostic)")
        case .terminated(let status):
          transcript.append("\(timestamp()) EXIT  \(status)")
          throw IntegrationError.engineExited(status)
        }
      }
      throw IntegrationError.outputClosed
    }

    func writeTranscript(to url: URL) throws {
      try Data((transcript.joined(separator: "\n") + "\n").utf8).write(to: url, options: .atomic)
    }

    private func timestamp() -> String {
      ISO8601DateFormatter().string(from: Date())
    }
  }

  private enum IntegrationError: Error {
    case engineDidNotReturnMove(String)
    case engineExited(Int32)
    case outputClosed
  }
#endif
