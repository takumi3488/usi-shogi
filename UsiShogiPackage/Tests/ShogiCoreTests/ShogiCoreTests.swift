import Testing

@testable import ShogiCore

struct ShogiCoreTests {
  private func perft(_ position: Position, depth: Int) -> Int {
    guard depth > 0 else { return 1 }
    var nodes = 0
    for move in position.legalMoves() {
      do {
        nodes += perft(try position.applying(move), depth: depth - 1)
      } catch {
        Issue.record("legalMoves produced an illegal move: \(move.usi)")
        return nodes
      }
    }
    return nodes
  }

  private func reason(for position: Position, _ move: Move) -> MoveError? {
    switch position.validate(move) {
    case .success: return nil
    case .failure(let error): return error
    }
  }

  @Test func startPositionPerft() {
    let position = Position.startpos
    #expect(
      position.legalDestinations(from: Square(file: 7, rank: 7)) == [Square(file: 7, rank: 6)])
    #expect(position.sfen == "lnsgkgsnl/1r5b1/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL b - 1")
    for (depth, expected) in zip(1...4, [30, 900, 25_470, 719_731]) {
      #expect(perft(position, depth: depth) == expected)
    }
  }

  @Test func complexPositionPerft() throws {
    let position = try Position(
      sfen: "l6nl/5+P1gk/2np1S3/p1p4Pp/3P2Sp1/1PPb2P1P/P5GS1/R8/LN4bKL w RGgsn5p 1"
    )
    #expect(perft(position, depth: 1) == 207)
    #expect(perft(position, depth: 2) == 28_684)
    #if !DEBUG
      #expect(perft(position, depth: 3) == 4_809_015)
    #endif
  }

  @Test func sfenRoundTripsBoardHandsSideAndPly() throws {
    let sfen = "l6nl/5+P1gk/2np1S3/p1p4Pp/3P2Sp1/1PPb2P1P/P5GS1/R8/LN4bKL w RGgsn5p 23"
    let position = try Position(sfen: sfen)
    #expect(position.sfen == sfen)
    #expect(position.sideToMove == .gote)
    #expect(position.ply == 22)
    #expect(position.senteHand.count(of: .rook) == 1)
    #expect(position.senteHand.count(of: .gold) == 1)
    #expect(position.goteHand.count(of: .gold) == 1)
    #expect(position.goteHand.count(of: .silver) == 1)
    #expect(position.goteHand.count(of: .knight) == 1)
    #expect(position.goteHand.count(of: .pawn) == 5)
    #expect(try Position(sfen: "sfen \(sfen)").sfen == sfen)
  }

  @Test func rejectsOverflowingSFENHandCounts() {
    do {
      _ = try Position(sfen: "4k4/9/9/9/9/9/9/9/4K4 b \(Int.max)P2P 1")
      Issue.record("overflowing duplicate hand counts should be rejected")
    } catch let error as SFENError {
      #expect(error == .invalidHand)
    } catch {
      Issue.record("unexpected error: \(error)")
    }
  }

  @Test func captureRejectsHandCountOverflow() throws {
    let position = try Position(sfen: "4k4/9/9/5p3/5R3/9/9/9/4K4 b \(Int.max)P 1")
    let move = try Move(usi: "4e4d")
    let before = position.sfen
    #expect(reason(for: position, move) == .handOverflow)
    #expect(!position.legalMoves().contains(move))
    do {
      _ = try position.applying(move)
      Issue.record("capturing beyond the hand count range should fail")
    } catch let error as MoveError {
      #expect(error == .handOverflow)
    }
    #expect(position.sfen == before)
  }

  @Test func usiMovesAndSquaresRoundTrip() throws {
    for notation in ["7g7f", "8h2b+", "P*5e"] {
      let move = try Move(usi: notation)
      #expect(move.usi == notation)
    }
    #expect(Square(usi: "7g") == Square(file: 7, rank: 7))
    #expect(Square(usi: "0g") == nil)
    #expect(Square(usi: "7j") == nil)
  }

  @Test func rejectsNifuAndDeadRankDrops() throws {
    let nifu = try Position(sfen: "4k4/9/9/9/9/9/4P4/9/4K4 b P 1")
    let pawnDrop = try Move(usi: "P*5e")
    #expect(reason(for: nifu, pawnDrop) == .nifu)
    #expect(!nifu.legalDestinations(forHand: .pawn).contains(Square(file: 5, rank: 5)))

    let deadRank = try Position(sfen: "8k/9/9/9/9/9/9/9/4K4 b PNL 1")
    #expect(reason(for: deadRank, try Move(usi: "P*5a")) == .deadRankDrop)
    #expect(reason(for: deadRank, try Move(usi: "N*5b")) == .deadRankDrop)
    #expect(reason(for: deadRank, try Move(usi: "L*5a")) == .deadRankDrop)
  }

  @Test func forcedPromotionForPawnLanceAndKnight() throws {
    let cases = [
      ("8k/4P4/9/9/9/9/9/9/4K4 b - 1", "5b5a"),
      ("8k/4L4/9/9/9/9/9/9/4K4 b - 1", "5b5a"),
      ("8k/9/4N4/9/9/9/9/9/4K4 b - 1", "5c4a"),
      ("8K/9/9/9/9/9/9/4p4/k8 w - 1", "5h5i"),
      ("8K/9/9/9/9/9/9/4l4/k8 w - 1", "5h5i"),
      ("8K/9/9/9/9/9/4n4/9/k8 w - 1", "5g4i"),
    ]
    for (sfen, notation) in cases {
      let position = try Position(sfen: sfen)
      let move = try Move(usi: notation)
      let from = try #require(Square(usi: String(notation.prefix(2))))
      let to = try #require(Square(usi: String(notation.dropFirst(2).prefix(2))))
      #expect(position.promotionOptions(from: from, to: to) == .forced)
      #expect(reason(for: position, move) == .mustPromote)
      #expect(position.isLegal(try Move(usi: "\(notation)+")))
    }
  }

  @Test func optionalPromotionEnteringAndLeavingZone() throws {
    let leavingZone = try Position(sfen: "8k/9/4S4/9/9/9/9/9/4K4 b - 1")
    let leaveMove = try Move(usi: "5c4d")
    #expect(
      leavingZone.promotionOptions(from: Square(file: 5, rank: 3), to: Square(file: 4, rank: 4))
        == .optional)
    #expect(leavingZone.isLegal(leaveMove))
    #expect(leavingZone.isLegal(try Move(usi: "5c4d+")))

    let enteringZone = try Position(sfen: "8k/9/9/4S4/9/9/9/9/4K4 b - 1")
    #expect(
      enteringZone.promotionOptions(from: Square(file: 5, rank: 4), to: Square(file: 4, rank: 3))
        == .optional)
    #expect(enteringZone.isLegal(try Move(usi: "5d4c")))
    #expect(enteringZone.isLegal(try Move(usi: "5d4c+")))
    #expect(reason(for: enteringZone, try Move(usi: "5d4e+")) == .cannotPromote)
  }

  @Test func rejectsMovesThatLeaveOwnKingInCheckWithoutChangingPosition() throws {
    let position = try Position(sfen: "4r3k/9/9/9/4G4/9/9/9/4K4 b - 1")
    let before = position.sfen
    let move = try Move(usi: "5e4e")
    #expect(reason(for: position, move) == .leavesKingInCheck)
    do {
      _ = try position.applying(move)
      Issue.record("applying an illegal pinned-piece move should fail")
    } catch let error as MoveError {
      #expect(error == .leavesKingInCheck)
    }
    #expect(position.sfen == before)
  }

  @Test func pawnDropMateIsRejectedButCheckingPawnDropIsLegal() throws {
    let mate = try Position(sfen: "4k4/9/3RGR3/9/9/9/9/9/4K4 b P 1")
    let pawnDrop = try Move(usi: "P*5b")
    #expect(reason(for: mate, pawnDrop) == .uchifuzume)

    let checkNotMate = try Position(sfen: "4k4/9/3RG4/9/9/9/9/9/4K4 b P 1")
    #expect(checkNotMate.isLegal(pawnDrop))
    let afterDrop = try checkNotMate.applying(pawnDrop)
    #expect(!afterDrop.isCheckmate)
  }

  @Test func enteringKingPointThresholdsIncludeHandPieces() throws {
    let senteAtThreshold = try Position(sfen: "GGGGGGGGG/GK7/9/9/9/9/9/9/4k4 b 3R3P 1")
    let senteBelowThreshold = try Position(sfen: "GGGGGGGGG/GK7/9/9/9/9/9/9/4k4 b 3R2P 1")
    #expect(senteAtThreshold.canDeclareWin(for: .sente))
    #expect(!senteBelowThreshold.canDeclareWin(for: .sente))

    let senteTooFewPieces = try Position(sfen: "GGGGGGGGG/K8/9/9/9/9/9/9/4k4 b 4R 1")
    #expect(!senteTooFewPieces.canDeclareWin(for: .sente))
    let senteInCheck = try Position(
      sfen: "GGGGGGGGG/GK7/9/9/9/9/9/1r7/4k4 b 3R3P 1"
    )
    #expect(senteInCheck.isInCheck(for: .sente))
    #expect(!senteInCheck.canDeclareWin(for: .sente))

    let goteAtThreshold = try Position(sfen: "4K4/9/9/9/9/9/9/gk7/ggggggggg w 3r2p 1")
    let goteBelowThreshold = try Position(sfen: "4K4/9/9/9/9/9/9/gk7/ggggggggg w 3r1p 1")
    #expect(goteAtThreshold.canDeclareWin(for: .gote))
    #expect(!goteBelowThreshold.canDeclareWin(for: .gote))
  }

  @Test func positionHistoryDetectsFourfoldAndPerpetualCheck() throws {
    let start = try Position(sfen: "4k4/9/9/9/9/9/9/9/4K4 b - 1")
    var drawHistory = PositionHistory(startingAt: start)
    #expect(drawHistory.append(start) == nil)
    #expect(drawHistory.append(start) == nil)
    #expect(drawHistory.append(start) == .draw)

    let checking = try Position(sfen: "4k4/9/9/9/9/9/9/4R4/4K4 w - 1")
    #expect(checking.isInCheck)
    var checkingHistory = PositionHistory(startingAt: start)
    #expect(checkingHistory.append(checking) == nil)
    #expect(checkingHistory.append(start) == nil)
    #expect(checkingHistory.append(checking) == nil)
    #expect(checkingHistory.append(start) == nil)
    #expect(checkingHistory.append(checking) == nil)
    #expect(checkingHistory.append(start) == .perpetualCheckLoser(.sente))
  }
}
