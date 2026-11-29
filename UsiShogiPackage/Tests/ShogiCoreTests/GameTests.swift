import Testing

@testable import ShogiCore

struct GameTests {
  private let t0 = ContinuousClock.now

  private func at(_ milliseconds: Int64) -> GameClock.Instant { t0 + .milliseconds(milliseconds) }

  private func move(_ usi: String) -> Move { try! Move(usi: usi) }

  private func started(
    sente: PlayerKind = .human, gote: PlayerKind = .engine,
    main: Int64 = 600_000, byoyomi: Int64 = 10_000, position: Position = .startpos
  ) -> Game {
    var game = Game(
      sente: sente, gote: gote,
      timeControl: TimeControl(mainMilliseconds: main, byoyomiMilliseconds: byoyomi),
      initialPosition: position)
    game.start(at: at(0))
    return game
  }

  @Test func byoyomiAcceptsJustBeforeDeadlineAndLosesAtDeadline() {
    var game = started(main: 1000, byoyomi: 2000)
    // Main time 1 s is used up, then 1999 ms of byoyomi: still in time.
    #expect(game.submit(move("7g7f"), by: .sente, at: at(2999)) == .accepted(1))
    #expect(game.clock.mainMilliseconds(for: .sente) == 0)
    #expect(game.submit(move("3c3d"), by: .gote, at: at(3500)) == .accepted(2))
    // Byoyomi resets for the next move: 1999 ms is fine again.
    #expect(game.submit(move("2g2f"), by: .sente, at: at(5499)) == .accepted(3))
    #expect(game.submit(move("8c8d"), by: .gote, at: at(5500)) == .accepted(4))
    // Exactly at the deadline (main 0 + byoyomi 2000) the mover has lost.
    #expect(game.submit(move("2f2e"), by: .sente, at: at(7500)) == .timedOut)
    #expect(game.result == .timeout(loser: .sente))
    #expect(game.record[game.current].move == .special(.timeUp))
    // A move that arrives after the end is not played.
    #expect(game.submit(move("8d8e"), by: .gote, at: at(7600)) == .ignoredAfterEnd)
    #expect(game.position.sfen == game.record[game.record.mainline[4]].position.sfen)
  }

  @Test func timerEndsGameAtDeadlineOnlyOnce() {
    var game = started(main: 0, byoyomi: 1000)
    game.checkTimeout(at: at(999))
    #expect(game.result == nil)
    game.checkTimeout(at: at(1000))
    #expect(game.result == .timeout(loser: .sente))
    let nodes = game.record.nodes.count
    game.checkTimeout(at: at(2000))
    game.interrupt(.disconnected, at: at(2000))
    #expect(game.record.nodes.count == nodes)
    #expect(game.result == .timeout(loser: .sente))
  }

  @Test func remainingTimeForGoExcludesTheRunningTurn() {
    var game = started(main: 60_000, byoyomi: 5_000)
    _ = game.submit(move("7g7f"), by: .sente, at: at(10_000))
    let remaining = game.clock.remainingMain(at: at(12_500))
    #expect(remaining.sente == 50_000)
    #expect(remaining.gote == 57_500)
    #expect(game.record[game.current].timeSpent == 10)
  }

  @Test func illegalHumanMoveIsRejectedWithoutChangingTheBoard() {
    var game = started()
    let before = game.position.sfen
    #expect(game.submit(move("7g7e"), by: .sente, at: at(100)) == .rejected(.illegalMovement))
    #expect(game.submit(move("P*5e"), by: .sente, at: at(100)) == .rejected(.noPieceInHand))
    #expect(game.position.sfen == before)
    #expect(game.result == nil)
    #expect(game.clock.running?.color == .sente)
    #expect(game.submit(move("3c3d"), by: .gote, at: at(100)) == .notYourTurn)
  }

  @Test func illegalEngineMoveInterruptsWithoutApplyingIt() throws {
    // Sente gold is pinned by the gote rook on file 5: moving it leaves the king in check.
    let position = try Position(sfen: "4k4/9/9/9/4r4/9/9/4G4/4K4 b - 1")
    var game = started(sente: .engine, gote: .human, position: position)
    #expect(game.submit(move("5h4g"), by: .sente, at: at(50)) == .rejected(.leavesKingInCheck))
    #expect(game.result == .interrupted(.engineProtocolError))
    #expect(game.position.sfen == position.sfen)
    #expect(game.result?.winner == nil)
    #expect(game.result?.usiGameover(for: .sente) == nil)
  }

  @Test func nifuFromEngineDoesNotChangeTheBoard() throws {
    let position = try Position(sfen: "4k4/9/9/9/9/9/4P4/9/4K4 b P 1")
    var game = started(sente: .engine, gote: .human, position: position)
    #expect(game.submit(move("P*5e"), by: .sente, at: at(10)) == .rejected(.nifu))
    #expect(game.position.sfen == position.sfen)
    #expect(game.result == .interrupted(.engineProtocolError))
  }

  @Test func resignationAndInterruptionAreDistinct() {
    var resigned = started()
    let wrongSide = resigned.resign(.gote, at: at(10))
    let resignedOK = resigned.resign(.sente, at: at(10))
    #expect(!wrongSide && resignedOK)
    #expect(resigned.result == .resignation(loser: .sente))
    #expect(resigned.result?.usiGameover(for: .gote) == "win")
    #expect(resigned.record[resigned.current].move == .special(.resign))

    var disconnected = started()
    disconnected.interrupt(.disconnected, at: at(10))
    #expect(disconnected.result == .interrupted(.disconnected))
    #expect(disconnected.result?.usiGameover(for: .gote) == nil)
    #expect(disconnected.record[disconnected.current].move == .special(.interrupt))
  }

  @Test func enteringKingDeclarationIsCheckedByTheGUI() throws {
    var pieces: [Square: Piece] = [
      Square(file: 5, rank: 1): Piece(kind: .king, color: .sente),
      Square(file: 5, rank: 9): Piece(kind: .king, color: .gote),
      Square(file: 9, rank: 1): Piece(kind: .rook, color: .sente),
      Square(file: 8, rank: 1): Piece(kind: .bishop, color: .sente),
    ]
    for file in [9, 8, 7, 6] {
      pieces[Square(file: file, rank: 2)] = Piece(kind: .gold, color: .sente)
    }
    for file in [4, 3, 2, 1] {
      pieces[Square(file: file, rank: 2)] = Piece(kind: .silver, color: .sente)
    }
    let winning = Position(board: pieces, senteHand: Hand(bishop: 1, rook: 1), sideToMove: .sente)
    #expect(winning.canDeclareWin(for: .sente))
    var game = started(position: winning)
    let declared = game.declareWin(.sente, at: at(10))
    #expect(declared)
    #expect(game.result == .declaration(winner: .sente))
    #expect(game.record[game.current].move == .special(.enteringKingWin))

    var human = started()
    let humanDeclared = human.declareWin(.sente, at: at(10))
    #expect(!humanDeclared)
    #expect(human.result == nil)

    var engine = started(sente: .engine, gote: .human)
    let engineDeclared = engine.declareWin(.sente, at: at(10))
    #expect(!engineDeclared)
    #expect(engine.result == .interrupted(.engineProtocolError))
  }

  @Test func checkmateAndRepetitionEndTheGame() throws {
    var mate = started(position: try Position(sfen: "8k/9/7G1/9/9/9/9/9/4K4 b G 1"))
    #expect(mate.submit(move("G*1b"), by: .sente, at: at(10)) == .accepted(1))
    #expect(mate.result == .checkmate(winner: .sente))
    #expect(mate.result?.usiGameover(for: .gote) == "lose")

    var repetition = started(sente: .human, gote: .human)
    var instant: Int64 = 0
    for _ in 0..<3 {
      for (usi, color) in [
        ("2h3h", Color.sente), ("8b7b", .gote), ("3h2h", .sente), ("7b8b", .gote),
      ] {
        instant += 10
        _ = repetition.submit(move(usi), by: color, at: at(instant))
      }
    }
    #expect(repetition.result == .repetitionDraw)
    #expect(repetition.result?.usiGameover(for: .sente) == "draw")
  }

  @Test func finishedGameExportsAsKIFU() throws {
    var game = started()
    _ = game.submit(move("7g7f"), by: .sente, at: at(3_000))
    _ = game.resign(.gote, at: at(8_000))
    let reread = try KIFFormat.parse(KIFFormat.write(game.record))
    #expect(
      reread.mainline.compactMap { reread[$0].move } == [.move(move("7g7f")), .special(.resign)])
    #expect(reread[reread.mainline[2]].timeSpent == 5)
  }
}
