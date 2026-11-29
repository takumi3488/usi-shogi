import Foundation
import Testing
import USIEngine

@Test func remoteClientEncodesEveryRequestWithWireKeys() async throws {
  let connection = ScriptedWebSocketConnection(frames: [remoteFrame("hello")])
  let client = RemoteEngineClient(connection: connection)
  await client.prepare()
  await client.setOptions(["USI_Ponder": "true", "MultiPV": "3"])
  await client.newGame()
  await client.go(
    EngineSearch(
      searchID: "normal-1",
      position: .startPosition,
      moves: ["7g7f"],
      mode: .normal,
      clock: USIClockSnapshot(btime: 12_000, wtime: 13_000, byoyomi: 1_000)
    ))
  await client.stop(searchID: "normal-1")
  await client.ponderHit(searchID: "ponder-1")
  await client.gameover(.draw)
  await client.go(
    EngineSearch(
      searchID: "analysis-1",
      position: .sfen("lnsgkgsnl/1r5b1/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL b - 1"),
      moves: [], mode: .analysis, clock: nil
    ))
  await client.quit()

  let sentFrames = await connection.sentFrames()
  let expectedFrames = [
    "{\"type\":\"prepare\"}",
    "{\"options\":{\"MultiPV\":\"3\",\"USI_Ponder\":\"true\"},\"type\":\"setOptions\"}",
    "{\"type\":\"newGame\"}",
    "{\"clock\":{\"btime\":12000,\"byoyomi\":1000,\"wtime\":13000},\"mode\":\"normal\",\"moves\":[\"7g7f\"],\"position\":\"startpos\",\"searchID\":\"normal-1\",\"type\":\"go\"}",
    "{\"searchID\":\"normal-1\",\"type\":\"stop\"}",
    "{\"searchID\":\"ponder-1\",\"type\":\"ponderhit\"}",
    "{\"result\":\"draw\",\"type\":\"gameover\"}",
    "{\"mode\":\"analysis\",\"moves\":[],\"position\":{\"sfen\":\"lnsgkgsnl\\/1r5b1\\/ppppppppp\\/9\\/9\\/9\\/PPPPPPPPP\\/1B5R1\\/LNSGKGSNL b - 1\"},\"searchID\":\"analysis-1\",\"type\":\"go\"}",
    "{\"type\":\"quit\"}",
  ]
  #expect(sentFrames == expectedFrames)
}

@Test func remoteClientDecodesReadyGameInfoBoundsMateAndBestmoves() async throws {
  let frames = [
    remoteFrame("hello", fields: ["profileID": "yaneuraou-material"]),
    remoteFrame("searchStarted", fields: ["searchID": "analysis-1"]),
    remoteFrame(
      "ready",
      fields: [
        "engine": ["name": "YaneuraOu", "author": "Team"],
        "options": [
          ["name": "MultiPV", "kind": "spin", "default": "1", "min": 1, "max": 10],
          ["name": "USI_Ponder", "kind": "check", "default": "false"],
        ],
      ]),
    remoteFrame("gameStarted"),
    remoteFrame(
      "info",
      fields: [
        "searchID": "analysis-1", "depth": 18, "seldepth": 24, "multipv": 2,
        "timeMs": 800, "nodes": 12_345, "nps": 50_000, "hashfull": 42,
        "score": ["cp": 34, "bound": "lower"], "pv": ["7g7f", "3c3d"], "unused": true,
      ]),
    remoteFrame(
      "info",
      fields: ["searchID": "analysis-1", "score": ["mate": -7, "bound": "upper"]]),
    remoteFrame(
      "bestmove",
      fields: ["searchID": "normal-1", "move": "7g7f", "ponder": "3c3d", "stopped": false]),
    remoteFrame("bestmove", fields: ["searchID": "normal-2", "move": "resign", "stopped": true]),
    remoteFrame("bestmove", fields: ["searchID": "normal-3", "move": "win", "stopped": false]),
  ]
  let connection = ScriptedWebSocketConnection(frames: frames)
  let client = RemoteEngineClient(connection: connection)
  let (recorder, collector) = collectRemoteEvents(from: client)
  defer { collector.cancel() }

  let ready = try await recorder.waitFor { if case .ready = $0 { true } else { false } }
  guard case .ready(let name, let author, let options) = ready else {
    Issue.record("Expected ready")
    return
  }
  #expect(name == "YaneuraOu")
  #expect(author == "Team")
  #expect(
    options == [
      USIOption(name: "MultiPV", type: .spin, defaultValue: "1", minimum: 1, maximum: 10),
      USIOption(name: "USI_Ponder", type: .check, defaultValue: "false"),
    ])
  let gameStarted = try await recorder.waitFor { $0 == .gameStarted }
  #expect(gameStarted == .gameStarted)

  let centipawn = try await recorder.waitFor {
    if case .info(searchID: "analysis-1", _) = $0 { true } else { false }
  }
  guard case .info(_, let info) = centipawn else {
    Issue.record("Expected info")
    return
  }
  #expect(info.depth == 18)
  #expect(info.selectiveDepth == 24)
  #expect(info.multiPV == 2)
  #expect(info.timeMilliseconds == 800)
  #expect(info.nodes == 12_345)
  #expect(info.nodesPerSecond == 50_000)
  #expect(info.hashFull == 42)
  #expect(info.score == USIScore.centipawns(34, bound: USIScoreBound.lower))
  #expect(info.principalVariation == ["7g7f", "3c3d"])

  let mate = try await recorder.waitFor {
    if case .info(searchID: "analysis-1", _) = $0 { true } else { false }
  }
  guard case .info(_, let mateInfo) = mate else {
    Issue.record("Expected mate info")
    return
  }
  #expect(mateInfo.score == USIScore.mate(-7, bound: USIScoreBound.upper))

  let moveResult = try await recorder.waitFor {
    if case .bestMove(let searchID, let move, let ponder, let stopped) = $0 {
      searchID == "normal-1" && move == .move("7g7f") && ponder == "3c3d" && !stopped
    } else {
      false
    }
  }
  #expect(
    moveResult == .bestMove(searchID: "normal-1", .move("7g7f"), ponder: "3c3d", stopped: false))
  let resignResult = try await recorder.waitFor {
    if case .bestMove(let searchID, let move, let ponder, let stopped) = $0 {
      searchID == "normal-2" && move == .resign && ponder == nil && stopped
    } else {
      false
    }
  }
  #expect(resignResult == .bestMove(searchID: "normal-2", .resign, ponder: nil, stopped: true))
  let winResult = try await recorder.waitFor {
    if case .bestMove(let searchID, let move, let ponder, let stopped) = $0 {
      searchID == "normal-3" && move == .win && ponder == nil && !stopped
    } else {
      false
    }
  }
  #expect(winResult == .bestMove(searchID: "normal-3", .win, ponder: nil, stopped: false))
  await client.quit()
}

@Test func remoteClientDropsForeignGenerationAndRoutesErrors() async throws {
  let frames = [
    remoteFrame("hello"),
    remoteFrame("info", fields: ["searchID": "foreign", "multipv": 1], sessionID: "old-session"),
    remoteFrame("info", fields: ["searchID": "current", "multipv": 1]),
    remoteFrame(
      "error",
      fields: ["code": "superseded", "message": "queued search replaced", "searchID": "queued-1"]),
    remoteFrame("error", fields: ["code": "invalidRequest", "message": "bad request"]),
    remoteFrame(
      "error",
      fields: ["code": "protocol", "message": "engine protocol failed", "searchID": "current"]),
  ]
  let connection = ScriptedWebSocketConnection(frames: frames)
  let client = RemoteEngineClient(connection: connection)
  let (recorder, collector) = collectRemoteEvents(from: client)
  defer { collector.cancel() }
  await client.go(
    EngineSearch(
      searchID: "current", position: .startPosition, moves: [], mode: .analysis, clock: nil))
  await client.go(
    EngineSearch(
      searchID: "queued-1", position: .startPosition, moves: [], mode: .analysis, clock: nil))

  let info = try await recorder.waitFor {
    if case .info(searchID: "current", _) = $0 { true } else { false }
  }
  #expect(info.mapInfoSearchID == "current")
  let hasForeignInfo = await recorder.contains {
    if case .info(searchID: "foreign", _) = $0 { true } else { false }
  }
  #expect(!hasForeignInfo)
  #expect(
    try await recorder.waitFor {
      $0 == .searchFailed(searchID: "queued-1", message: "queued search replaced")
    } == .searchFailed(searchID: "queued-1", message: "queued search replaced"))
  #expect(
    try await recorder.waitFor {
      $0 == .requestError(code: "invalidRequest", message: "bad request")
    } == .requestError(code: "invalidRequest", message: "bad request"))
  #expect(
    try await recorder.waitFor {
      $0 == .searchFailed(searchID: "current", message: "engine protocol failed")
    } == .searchFailed(searchID: "current", message: "engine protocol failed"))
  #expect(
    try await recorder.waitFor {
      if case .closed = $0 { true } else { false }
    }.isClosed)
  await client.quit()
}

@Test func remoteClientClosesOnEngineExitAndLeaseExpiry() async throws {
  for (code, searchID) in [("engineExited", Optional("failed-search")), ("leaseExpired", nil)] {
    let message = "remote session ended"
    var errorFields: [String: Any] = ["code": code, "message": message]
    if let searchID { errorFields["searchID"] = searchID }
    let connection = ScriptedWebSocketConnection(
      frames: [remoteFrame("hello"), remoteFrame("error", fields: errorFields)])
    let client = RemoteEngineClient(connection: connection)
    let (recorder, collector) = collectRemoteEvents(from: client)
    defer { collector.cancel() }

    if let searchID {
      let failed = try await recorder.waitFor {
        $0 == .searchFailed(searchID: searchID, message: message)
      }
      #expect(failed == .searchFailed(searchID: searchID, message: message))
    }
    let closed = try await recorder.waitFor {
      $0 == .closed(reason: message)
    }
    #expect(closed == .closed(reason: message))
    await client.quit()
  }
}

@Test func remoteClientReportsUnknownFramesAndSocketClosure() async throws {
  let connection = ScriptedWebSocketConnection(frames: [
    remoteFrame("hello"), remoteFrame("futureFrame"),
  ])
  let client = RemoteEngineClient(connection: connection)
  let (recorder, collector) = collectRemoteEvents(from: client)
  let (diagnostics, diagnosticCollector) = collectRemoteDiagnostics(from: client)
  defer {
    collector.cancel()
    diagnosticCollector.cancel()
  }
  await connection.finish()
  let diagnostic = try await diagnostics.waitFor { $0.contains("未知") }
  #expect(diagnostic.contains("futureFrame"))
  let closed = try await recorder.waitFor {
    if case .closed = $0 { true } else { false }
  }
  guard case .closed(let reason) = closed else {
    Issue.record("Expected close event")
    return
  }
  #expect(reason.contains("切断"))
}

@Test func remoteClientKeepsLeaseAliveWithWebSocketPing() async throws {
  let connection = ScriptedWebSocketConnection(frames: [remoteFrame("hello")])
  let client = RemoteEngineClient(
    connection: connection, pingIntervalNanoseconds: 10_000_000
  )
  let clock = ContinuousClock()
  let deadline = clock.now + .seconds(2)
  while await connection.pings() < 2 && clock.now < deadline {
    try await clock.sleep(for: .milliseconds(10))
  }
  let pings = await connection.pings()
  await client.quit()
  #expect(pings >= 2)
}

extension EngineClientEvent {
  fileprivate var mapInfoSearchID: String? {
    if case .info(let searchID, _) = self { searchID } else { nil }
  }

  fileprivate var isClosed: Bool {
    if case .closed = self { true } else { false }
  }
}
