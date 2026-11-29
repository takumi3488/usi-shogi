import Testing
import USIEngine

@Test func parsesUSIOptionWithSpacedNameAndComboValues() throws {
  let message = try #require(
    USIProtocol.parse(
      "option name Skill Level type combo default Normal var Easy var Normal var Very Hard")
  )
  guard case .option(let option) = message else {
    Issue.record("Expected an option message")
    return
  }
  #expect(option.name == "Skill Level")
  #expect(option.type == .combo)
  #expect(option.defaultValue == "Normal")
  #expect(option.variables == ["Easy", "Normal", "Very Hard"])
}

@Test func parsesSpinButtonAndMetadata() throws {
  let spin = try #require(
    USIProtocol.parse("option name USI_Hash type spin default 16 min 1 max 1024"))
  guard case .option(let hash) = spin else {
    Issue.record("Expected a spin option")
    return
  }
  #expect(hash.name == "USI_Hash")
  #expect(hash.defaultValue == "16")
  #expect(hash.minimum == 1)
  #expect(hash.maximum == 1024)

  let button = try #require(USIProtocol.parse("option name Clear Hash type button"))
  guard case .option(let clear) = button else {
    Issue.record("Expected a button option")
    return
  }
  #expect(clear.type == .button)
  #expect(clear.defaultValue == nil)
  #expect(USIProtocol.parse("id name YaneuraOu 9.00") == .idName("YaneuraOu 9.00"))
  #expect(USIProtocol.parse("id author Yaneurao Team") == .idAuthor("Yaneurao Team"))
  #expect(USIProtocol.parse("usiok") == .usiOK)
  #expect(USIProtocol.parse("readyok") == .readyOK)
}

@Test func parsesInfoAndConvertsBoundsToSentePerspective() throws {
  let message = try #require(
    USIProtocol.parse(
      "info depth 18 seldepth 24 multipv 2 score cp 75 lowerbound nodes 12345 nps 9000 time 140 hashfull 8 pv 7g7f 3c3d"
    )
  )
  guard case .info(let info) = message else {
    Issue.record("Expected info")
    return
  }
  #expect(info.depth == 18)
  #expect(info.selectiveDepth == 24)
  #expect(info.multiPV == 2)
  #expect(info.nodes == 12_345)
  #expect(info.nodesPerSecond == 9_000)
  #expect(info.timeMilliseconds == 140)
  #expect(info.hashFull == 8)
  #expect(info.principalVariation == ["7g7f", "3c3d"])
  #expect(info.score == .centipawns(75, bound: .lower))
  #expect(info.score?.sentePerspective(sideToMove: .gote) == .centipawns(-75, bound: .upper))

  let mate = try #require(USIProtocol.parse("info score mate -3 upperbound pv resign"))
  guard case .info(let mateInfo) = mate else {
    Issue.record("Expected mate info")
    return
  }
  #expect(mateInfo.score?.sentePerspective(sideToMove: .gote) == .mate(3, bound: .lower))
  #expect(mateInfo.principalVariation == ["resign"])
}

@Test func parsesBestmoveAndStringMessages() throws {
  #expect(
    USIProtocol.parse("bestmove 7g7f ponder 3c3d") == .bestMove(.move("7g7f"), ponder: "3c3d")
  )
  #expect(USIProtocol.parse("bestmove resign") == .bestMove(.resign, ponder: nil))
  #expect(USIProtocol.parse("bestmove win") == .bestMove(.win, ponder: nil))
  #expect(USIProtocol.parse("string hash cleared") == .string("hash cleared"))
  #expect(USIProtocol.parse("info string search started") == .string("search started"))
  #expect(USIProtocol.parse("unknown message") == nil)
}

@Test func encodesUSICommandsAndPositions() {
  #expect(USICommand.usi.line == "usi")
  #expect(USICommand.setOption(name: "Clear Hash", value: nil).line == "setoption name Clear Hash")
  #expect(
    USICommand.setOption(name: "USI_Hash", value: "64").line == "setoption name USI_Hash value 64")
  #expect(USICommand.isReady.line == "isready")
  #expect(USICommand.newGame.line == "usinewgame")
  #expect(
    USIPosition(base: .startPosition, moves: ["7g7f", "3c3d"]).command
      == "position startpos moves 7g7f 3c3d"
  )
  #expect(
    USIPosition(
      base: .sfen("lnsgkgsnl/1r5b1/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL b - 1"),
      moves: ["7g7f"]
    ).command
      == "position sfen lnsgkgsnl/1r5b1/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL b - 1 moves 7g7f"
  )
  #expect(
    USICommand.go(btime: 12_000, wtime: 10_000, byoyomi: 1_000).line
      == "go btime 12000 wtime 10000 byoyomi 1000")
  #expect(USICommand.goPonder.line == "go ponder")
  #expect(USICommand.goInfinite.line == "go infinite")
  #expect(USICommand.stop.line == "stop")
  #expect(USICommand.ponderHit.line == "ponderhit")
  #expect(USICommand.gameover(.draw).line == "gameover draw")
  #expect(USICommand.quit.line == "quit")
}
