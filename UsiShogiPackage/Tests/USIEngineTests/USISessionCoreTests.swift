import Testing
import USIEngine

@Test func normalHandshakeOneMoveTest() {
  var core = USISessionCore()
  #expect(lines(core.handle(.start)) == ["usi"])
  _ = core.handle(.engineMessage(.idName("Fixture Engine")))
  _ = core.handle(.engineMessage(.option(.init(name: "USI_Hash", type: .spin, defaultValue: "16"))))
  _ = core.handle(.engineMessage(.usiOK))
  #expect(core.state.session == .configuring)
  #expect(
    lines(core.handle(.prepare(options: ["USI_Hash": .value("32")]))) == [
      "setoption name USI_Hash value 32", "isready",
    ])
  _ = core.handle(.engineMessage(.readyOK))
  #expect(lines(core.handle(.newGame)) == ["usinewgame"])
  _ = core.handle(.startGame(sente: .engine, gote: .human, first: .sente))

  let search = USISearchRequest(
    mode: .normal,
    position: .init(base: .startPosition),
    positionId: 0,
    sideToMove: .sente,
    clock: .init(btime: 60_000, wtime: 60_000, byoyomi: 1_000)
  )
  #expect(
    lines(core.handle(.search(search))) == [
      "position startpos", "go btime 60000 wtime 60000 byoyomi 1000",
    ])
  let info = core.handle(
    .engineMessage(.info(.init(depth: 1, score: .centipawns(25, bound: .none)))))
  #expect(
    info.notices.contains {
      if case .info(searchId: 1, positionId: 0, _) = $0 { true } else { false }
    })
  let best = core.handle(.engineMessage(.bestMove(.move("7g7f"), ponder: "3c3d")))
  #expect(
    best.notices.contains {
      if case .bestMove(
        searchId: 1, positionId: 0, .move("7g7f"), ponder: "3c3d", accepted: true
      ) = $0 {
        true
      } else {
        false
      }
    })
  #expect(core.state.session == .ready)
  #expect(core.state.game == .playing)
  #expect(core.state.goIssued == 1)
  #expect(core.state.acceptedBestmoves == 1)
  #expect(core.state.resolvedSearches == 1)
  #expect(core.state.ply == 1)
  #expect(core.state.side == .gote)
  #expect(core.combinedInvariant)
}

@Test func ponderHitTest() {
  var core = playingEngineCore()
  completeNormalMove(&core, ponder: "3c3d")
  let ponder = request(.ponder, positionId: 2, side: .sente)
  #expect(lines(core.handle(.search(ponder))) == ["position startpos", "go ponder"])
  #expect(core.state.session == .pondering)
  #expect(
    core.handle(.engineMessage(.bestMove(.move("2g2f"), ponder: nil))).notices.contains {
      if case .diagnostic = $0 { true } else { false }
    })
  #expect(core.state.session == .pondering)
  #expect(core.state.outstanding)
  #expect(lines(core.handle(.ponderHit(positionId: 2))) == ["ponderhit"])
  #expect(core.state.session == .thinking)
  #expect(core.state.side == .sente)
  #expect(core.state.positionId == 2)
  _ = core.handle(.engineMessage(.info(.init(score: .centipawns(10, bound: .lower)))))
  let best = core.handle(.engineMessage(.bestMove(.move("2g2f"), ponder: nil)))
  #expect(
    best.notices.contains {
      if case .bestMove(searchId: 2, positionId: 2, _, ponder: _, accepted: true) = $0 {
        true
      } else {
        false
      }
    })
  #expect(core.state.session == .ready)
  #expect(core.state.acceptedBestmoves == 2)
  #expect(core.state.positionId == 3)
  #expect(core.state.side == .gote)
  #expect(core.combinedInvariant)
}

@Test func ponderMissDiscardsBestmoveTest() {
  var core = playingEngineCore()
  completeNormalMove(&core, ponder: "3c3d")
  _ = core.handle(.search(request(.ponder, positionId: 2, side: .sente)))
  let realPosition = request(.normal, positionId: 3, side: .sente)
  #expect(lines(core.handle(.ponderMiss(realPosition))) == ["stop"])
  #expect(core.state.session == .stopping)
  #expect(core.state.positionId == 3)
  #expect(core.state.side == .sente)
  let transition = core.handle(.engineMessage(.bestMove(.move("2g2f"), ponder: nil)))
  #expect(lines(transition) == ["position startpos", "go btime 0 wtime 0 byoyomi 0"])
  #expect(core.state.session == .thinking)
  #expect(core.state.searchPositionId == 3)
  #expect(core.state.searchId == 3)
  #expect(core.state.goIssued == 3)
  #expect(core.state.acceptedBestmoves == 1)
  #expect(core.state.discardedBestmoves == 1)
  #expect(core.combinedInvariant)
}

@Test func prematurePonderBestmoveDoesNotCloseSearchTest() {
  var core = playingEngineCore()
  completeNormalMove(&core, ponder: "3c3d")
  _ = core.handle(.search(request(.ponder, positionId: 2, side: .sente)))
  let early = core.handle(.engineMessage(.bestMove(.move("2g2f"), ponder: nil)))
  #expect(early.notices.contains { if case .diagnostic = $0 { true } else { false } })
  #expect(core.state.session == .pondering)
  #expect(core.state.outstanding)
  _ = core.handle(.ponderHit(positionId: 2))
  _ = core.handle(.engineMessage(.bestMove(.move("2g2f"), ponder: nil)))
  #expect(core.state.acceptedBestmoves == 2)
  #expect(core.state.resolvedSearches == 2)
  #expect(core.combinedInvariant)
}

@Test func analysisStopPositionChangeTest() {
  var core = readyCore()
  let first = request(.analysis, positionId: 0, side: .sente)
  #expect(lines(core.handle(.search(first))) == ["position startpos", "go infinite"])
  _ = core.handle(.engineMessage(.info(.init(multiPV: 1, score: .centipawns(20, bound: .none)))))
  #expect(core.state.displayedInfo)
  #expect(lines(core.handle(.stop)) == ["stop"])
  let replacement = request(.analysis, positionId: 1, side: .gote)
  #expect(core.handle(.analysisPositionChange(replacement)).commands.isEmpty)
  #expect(core.state.positionId == 1)
  #expect(!core.state.displayedInfo)
  let terminal = core.handle(.engineMessage(.bestMove(.move("7g7f"), ponder: nil)))
  #expect(lines(terminal) == ["position startpos", "go infinite"])
  #expect(core.state.session == .analyzing)
  #expect(core.state.searchPositionId == 1)
  #expect(core.state.searchId == 2)
  let info = core.handle(.engineMessage(.info(.init(score: .centipawns(50, bound: .lower)))))
  #expect(
    info.notices.contains {
      if case .info(searchId: 2, positionId: 1, let value) = $0 {
        value.score == .centipawns(-50, bound: .upper)
      } else {
        false
      }
    })
  #expect(core.state.displayedInfo)
  #expect(core.state.displayedInfoPositionId == core.state.positionId)
  #expect(core.combinedInvariant)
}

@Test func crashDuringThinkingTest() {
  var core = playingEngineCore()
  _ = core.handle(.search(request(.normal, positionId: 0, side: .sente)))
  _ = core.handle(.crash)
  #expect(core.state.session == .crashed)
  #expect(core.state.game == .ended)
  #expect(core.state.gameResult == .engineCrashAbort)
  #expect(!core.state.outstanding)
  #expect(core.state.resolvedSearches == 1)
  #expect(core.handle(.sendGameover).commands.isEmpty)
  _ = core.handle(.restart)
  #expect(core.state.session == .notStarted)
  #expect(core.combinedInvariant)
}

@Test func bestmoveIdleIgnoredTest() {
  var core = readyCore()
  let transition = core.handle(.engineMessage(.bestMove(.move("7g7f"), ponder: nil)))
  #expect(transition.notices.contains { if case .diagnostic = $0 { true } else { false } })
  #expect(core.state.session == .ready)
  #expect(!core.state.outstanding)
  #expect(core.state.acceptedBestmoves == 0)
  #expect(core.state.goIssued == 0)
  #expect(core.combinedInvariant)
}

@Test func quitBlocksFurtherGuiMessagesTest() {
  var core = USISessionCore()
  _ = core.handle(.start)
  #expect(lines(core.handle(.quit)) == ["quit"])
  #expect(core.state.session == .quit)
  #expect(core.handle(.prepare(options: ["Hash": .value("32")])).commands.isEmpty)
  #expect(core.handle(.start).commands.isEmpty)
  #expect(core.state.session == .quit)
  #expect(core.combinedInvariant)
}

@Test func crashBlocksFurtherGuiMessagesTest() {
  var core = USISessionCore()
  _ = core.handle(.start)
  _ = core.handle(.crash)
  #expect(core.state.session == .crashed)
  #expect(core.handle(.prepare(options: ["Hash": .value("32")])).commands.isEmpty)
  #expect(core.handle(.start).commands.isEmpty)
  #expect(core.state.session == .crashed)
  #expect(core.combinedInvariant)
}

@Test func timeoutByoyomiExhaustedTest() {
  var core = USISessionCore()
  _ = core.handle(.startGame(sente: .human, gote: .human, first: .sente))
  _ = core.handle(.clockTick)
  #expect(core.state.senteMain == 0)
  #expect(core.state.game == .playing)
  _ = core.handle(.clockTick)
  #expect(core.state.senteByoyomi == 1)
  #expect(core.state.game == .playing)
  _ = core.handle(.clockTick)
  #expect(core.state.senteByoyomi == 0)
  #expect(core.state.game == .ended)
  #expect(core.state.gameResult == .timeout(loser: .sente))
  #expect(core.combinedInvariant)
}

@Test func timeoutDuringSearchDiscardsBestmoveTest() {
  var core = playingEngineCore()
  _ = core.handle(.search(request(.normal, positionId: 0, side: .sente)))
  _ = core.handle(.clockTick)
  _ = core.handle(.clockTick)
  let timeout = core.handle(.clockTick)
  #expect(lines(timeout) == ["stop"])
  #expect(core.state.session == .stopping)
  #expect(core.state.gameResult == .timeout(loser: .sente))
  let best = core.handle(.engineMessage(.bestMove(.move("7g7f"), ponder: nil)))
  #expect(
    best.notices.contains {
      if case .bestMove(searchId: 1, positionId: 0, _, ponder: _, accepted: false) = $0 {
        true
      } else {
        false
      }
    })
  #expect(core.state.session == .ready)
  #expect(core.state.game == .ended)
  #expect(core.state.acceptedBestmoves == 0)
  #expect(core.state.discardedBestmoves == 1)
  #expect(core.state.ply == 0)
  #expect(lines(core.handle(.sendGameover)) == ["gameover lose"])
  #expect(!core.state.gameoverPending)
  #expect(!core.state.readyAcknowledged)
  #expect(core.combinedInvariant)
}
@Test func newGameAfterGameoverResetsCoreGameState() {
  var core = playingEngineCore()
  _ = core.handle(.clockTick)
  _ = core.handle(.clockTick)
  _ = core.handle(.search(request(.normal, positionId: 0, side: .sente)))
  _ = core.handle(.engineMessage(.bestMove(.resign, ponder: nil)))
  #expect(core.state.game == .ended)
  _ = core.handle(.sendGameover)
  _ = core.handle(.prepare(options: [:]))
  _ = core.handle(.engineMessage(.readyOK))
  #expect(lines(core.handle(.newGame)) == ["usinewgame"])
  #expect(core.state.game == .setup)
  #expect(core.state.gameResult == .none)
  #expect(core.state.ply == 0)
  #expect(core.state.positionId == 0)
  #expect(core.state.senteMain == 1)
  #expect(core.state.senteByoyomi == 2)
  #expect(core.combinedInvariant)
}

@Test func oneGoPerConnectionAndSetOptionsWaitForReady() {
  var core = playingEngineCore()
  let request = request(.normal, positionId: 0, side: .sente)
  _ = core.handle(.search(request))
  #expect(core.handle(.search(request)).commands.isEmpty)
  #expect(core.handle(.prepare(options: ["USI_Hash": .value("64")])).commands.isEmpty)
  #expect(core.state.goIssued == 1)
  _ = core.handle(.engineMessage(.bestMove(.move("7g7f"), ponder: nil)))
  #expect(core.handle(.prepare(options: ["USI_Hash": .value("64")])).commands.isEmpty)
  #expect(core.state.session == .ready)
  #expect(core.combinedInvariant)
}

@Test func seededRandomWalkPreservesCombinedInvariant() {
  var core = USISessionCore()
  var seed: UInt64 = 0x93
  for _ in 0..<5_000 {
    seed = seed &* 6_364_136_223_846_793_005 &+ 1
    let request = USISearchRequest(
      mode: [.normal, .ponder, .analysis][Int(seed % 3)],
      position: .init(base: .startPosition),
      positionId: core.state.positionId,
      sideToMove: core.state.side
    )
    let event: USISessionEvent
    switch (seed >> 8) % 19 {
    case 0: event = .start
    case 1: event = .engineMessage(.usiOK)
    case 2: event = .engineMessage(.readyOK)
    case 3: event = .prepare(options: ["USI_Hash": .value("64")])
    case 4: event = .newGame
    case 5: event = .startGame(sente: .engine, gote: .human, first: .sente)
    case 6: event = .humanMove
    case 7: event = .search(request)
    case 8: event = .ponderHit(positionId: request.positionId)
    case 9:
      event = .ponderMiss(
        USISearchRequest(
          mode: .normal, position: request.position, positionId: request.positionId + 1,
          sideToMove: request.sideToMove
        ))
    case 10:
      event = .analysisPositionChange(
        USISearchRequest(
          mode: .analysis, position: request.position, positionId: request.positionId + 1,
          sideToMove: request.sideToMove
        ))
    case 11: event = .stop
    case 12: event = .engineMessage(.info(.init(score: .centipawns(1, bound: .none))))
    case 13: event = .engineMessage(.bestMove(.move("7g7f"), ponder: nil))
    case 14: event = .clockTick
    case 15: event = .finishGame(.timeout(loser: .sente))
    case 16: event = .sendGameover
    case 17: event = .crash
    default: event = seed & 1 == 0 ? .restart : .quit
    }
    _ = core.handle(event)
    #expect(core.combinedInvariant)
  }
}

private func readyCore() -> USISessionCore {
  var core = USISessionCore()
  _ = core.handle(.start)
  _ = core.handle(.engineMessage(.usiOK))
  _ = core.handle(.prepare(options: [:]))
  _ = core.handle(.engineMessage(.readyOK))
  _ = core.handle(.newGame)
  return core
}

private func playingEngineCore() -> USISessionCore {
  var core = readyCore()
  _ = core.handle(.startGame(sente: .engine, gote: .human, first: .sente))
  return core
}

private func completeNormalMove(_ core: inout USISessionCore, ponder: String?) {
  _ = core.handle(
    .search(request(.normal, positionId: core.state.positionId, side: core.state.side)))
  _ = core.handle(.engineMessage(.bestMove(.move("7g7f"), ponder: ponder)))
}

private func request(_ mode: USISearchMode, positionId: Int, side: USISide) -> USISearchRequest {
  USISearchRequest(
    mode: mode,
    position: .init(base: .startPosition),
    positionId: positionId,
    sideToMove: side
  )
}

private func lines(_ transition: USISessionTransition) -> [String] {
  transition.commands.map(\.line)
}
