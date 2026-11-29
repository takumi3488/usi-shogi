public struct Position: Sendable {
  private struct Offset: Sendable {
    let file: Int
    let forwardRank: Int
  }

  public private(set) var board: [Piece?]
  public private(set) var senteHand: Hand
  public private(set) var goteHand: Hand
  public private(set) var sideToMove: Color
  public private(set) var ply: Int

  private static let pawnSteps = [Offset(file: 0, forwardRank: 1)]
  private static let knightSteps = [
    Offset(file: -1, forwardRank: 2), Offset(file: 1, forwardRank: 2),
  ]
  private static let silverSteps = [
    Offset(file: -1, forwardRank: 1), Offset(file: 0, forwardRank: 1),
    Offset(file: 1, forwardRank: 1), Offset(file: -1, forwardRank: -1),
    Offset(file: 1, forwardRank: -1),
  ]
  private static let goldSteps = [
    Offset(file: -1, forwardRank: 1), Offset(file: 0, forwardRank: 1),
    Offset(file: 1, forwardRank: 1), Offset(file: -1, forwardRank: 0),
    Offset(file: 1, forwardRank: 0), Offset(file: 0, forwardRank: -1),
  ]
  private static let kingSteps = [
    Offset(file: -1, forwardRank: 1), Offset(file: 0, forwardRank: 1),
    Offset(file: 1, forwardRank: 1), Offset(file: -1, forwardRank: 0),
    Offset(file: 1, forwardRank: 0), Offset(file: -1, forwardRank: -1),
    Offset(file: 0, forwardRank: -1), Offset(file: 1, forwardRank: -1),
  ]
  private static let bishopRays = [
    Offset(file: -1, forwardRank: -1), Offset(file: 1, forwardRank: -1),
    Offset(file: -1, forwardRank: 1), Offset(file: 1, forwardRank: 1),
  ]
  private static let rookRays = [
    Offset(file: 0, forwardRank: -1), Offset(file: 0, forwardRank: 1),
    Offset(file: -1, forwardRank: 0), Offset(file: 1, forwardRank: 0),
  ]
  private static let lanceRays = [Offset(file: 0, forwardRank: 1)]
  private static let horseSteps = [
    Offset(file: 0, forwardRank: -1), Offset(file: 0, forwardRank: 1),
    Offset(file: -1, forwardRank: 0), Offset(file: 1, forwardRank: 0),
  ]
  private static let dragonSteps = [
    Offset(file: -1, forwardRank: -1), Offset(file: 1, forwardRank: -1),
    Offset(file: -1, forwardRank: 1), Offset(file: 1, forwardRank: 1),
  ]

  private init(board: [Piece?], senteHand: Hand, goteHand: Hand, sideToMove: Color, ply: Int) {
    self.board = board
    self.senteHand = senteHand
    self.goteHand = goteHand
    self.sideToMove = sideToMove
    self.ply = ply
  }

  public init(
    board pieces: [Square: Piece],
    senteHand: Hand = Hand(),
    goteHand: Hand = Hand(),
    sideToMove: Color = .sente,
    ply: Int = 0
  ) {
    precondition(ply >= 0 && ply < Int.max)
    var board = [Piece?](repeating: nil, count: 81)
    for (square, piece) in pieces {
      board[square.index] = piece
    }
    self.init(
      board: board, senteHand: senteHand, goteHand: goteHand, sideToMove: sideToMove, ply: ply)
  }

  public init(sfen: String) throws {
    let fields = sfen.split(whereSeparator: \.isWhitespace)
    let values = fields.first == "sfen" ? Array(fields.dropFirst()) : Array(fields[...])
    guard values.count == 4 else { throw SFENError.invalidFieldCount }

    var board = [Piece?](repeating: nil, count: 81)
    let ranks = values[0].split(separator: "/", omittingEmptySubsequences: false)
    guard ranks.count == 9 else { throw SFENError.invalidBoard }
    for (rankIndex, row) in ranks.enumerated() {
      var file = 9
      var promoted = false
      for byte in row.utf8 {
        if byte == 43 {
          guard !promoted else { throw SFENError.invalidBoard }
          promoted = true
          continue
        }
        if (49...57).contains(byte) {
          guard !promoted else { throw SFENError.invalidBoard }
          let emptyCount = Int(byte - 48)
          guard file - emptyCount + 1 >= 1 else { throw SFENError.invalidBoard }
          file -= emptyCount
          continue
        }
        guard let kind = PieceKind.parse(sfenLetter: byte, promoted: promoted) else {
          throw SFENError.invalidBoard
        }
        let color: Color = byte >= 97 && byte <= 122 ? .gote : .sente
        guard file >= 1 else { throw SFENError.invalidBoard }
        let square = Square(file: file, rank: rankIndex + 1)
        board[square.index] = Piece(kind: kind, color: color)
        file -= 1
        promoted = false
      }
      guard file == 0, !promoted else { throw SFENError.invalidBoard }
    }

    let sideToMove: Color
    switch values[1] {
    case "b": sideToMove = .sente
    case "w": sideToMove = .gote
    default: throw SFENError.invalidSideToMove
    }

    var senteHand = Hand()
    var goteHand = Hand()
    if values[2] != "-" {
      var count = 0
      var hasCount = false
      for byte in values[2].utf8 {
        if (48...57).contains(byte) {
          let digit = Int(byte - 48)
          let (multiplied, multiplyOverflow) = count.multipliedReportingOverflow(by: 10)
          let (updated, addOverflow) = multiplied.addingReportingOverflow(digit)
          guard !multiplyOverflow, !addOverflow else { throw SFENError.invalidHand }
          count = updated
          hasCount = true
          continue
        }
        guard let handPiece = PieceKind.handPiece(sfenLetter: byte) else {
          throw SFENError.invalidHand
        }
        let number = hasCount ? count : 1
        guard number > 0 else { throw SFENError.invalidHand }
        let currentCount =
          handPiece.color == .sente
          ? senteHand.count(of: handPiece.kind)
          : goteHand.count(of: handPiece.kind)
        let (_, countOverflow) = currentCount.addingReportingOverflow(number)
        guard !countOverflow else { throw SFENError.invalidHand }
        if handPiece.color == .sente {
          senteHand.add(handPiece.kind, count: number)
        } else {
          goteHand.add(handPiece.kind, count: number)
        }
        count = 0
        hasCount = false
      }
      guard !hasCount else { throw SFENError.invalidHand }
    }

    guard let moveNumber = Int(values[3]), moveNumber > 0 else { throw SFENError.invalidPly }
    self.init(
      board: board,
      senteHand: senteHand,
      goteHand: goteHand,
      sideToMove: sideToMove,
      ply: moveNumber - 1
    )
  }

  public static var startpos: Position {
    var board = [Piece?](repeating: nil, count: 81)
    for file in 1...9 {
      let backRankKind: PieceKind
      switch file {
      case 1, 9: backRankKind = .lance
      case 2, 8: backRankKind = .knight
      case 3, 7: backRankKind = .silver
      case 4, 6: backRankKind = .gold
      default: backRankKind = .king
      }
      board[Square(file: file, rank: 1).index] = Piece(kind: backRankKind, color: .gote)
      board[Square(file: file, rank: 3).index] = Piece(kind: .pawn, color: .gote)
      board[Square(file: file, rank: 7).index] = Piece(kind: .pawn, color: .sente)
      board[Square(file: file, rank: 9).index] = Piece(kind: backRankKind, color: .sente)
    }
    board[Square(file: 8, rank: 2).index] = Piece(kind: .rook, color: .gote)
    board[Square(file: 2, rank: 2).index] = Piece(kind: .bishop, color: .gote)
    board[Square(file: 8, rank: 8).index] = Piece(kind: .bishop, color: .sente)
    board[Square(file: 2, rank: 8).index] = Piece(kind: .rook, color: .sente)
    return Position(board: board, senteHand: Hand(), goteHand: Hand(), sideToMove: .sente, ply: 0)
  }

  public var sfen: String {
    var result = sfenWithoutPly
    result.append(" ")
    result.append(String(ply + 1))
    return result
  }

  public var repetitionKey: PositionKey { PositionKey(sfen: sfenWithoutPly) }

  public func piece(at square: Square) -> Piece? { board[square.index] }

  public func hand(for color: Color) -> Hand {
    color == .sente ? senteHand : goteHand
  }

  public var isInCheck: Bool { isInCheck(for: sideToMove) }

  public func isInCheck(for color: Color) -> Bool {
    guard let king = kingSquare(for: color) else { return false }
    return isSquareAttacked(king, by: color.opponent, after: nil)
  }

  public var isCheckmate: Bool {
    isInCheck && legalMoves().isEmpty
  }

  public func validate(_ move: Move) -> Result<Void, MoveError> {
    switch move {
    case .normal(let from, let to, let promote):
      guard let piece = piece(at: from) else { return .failure(.emptySource) }
      guard piece.color == sideToMove else { return .failure(.notYourPiece) }
      if from == to { return .failure(.illegalMovement) }
      if let target = self.piece(at: to) {
        if target.color == sideToMove { return .failure(.occupiedSquare) }
        if target.kind == .king { return .failure(.cannotCaptureKing) }
        if hand(for: sideToMove).count(of: target.kind.unpromoted) == Int.max {
          return .failure(.handOverflow)
        }
      }
      guard isMovementLegal(from: from, to: to, kind: piece.kind, color: piece.color, after: nil)
      else {
        return .failure(.illegalMovement)
      }
      switch promotionOptions(from: from, to: to) {
      case .unavailable where promote:
        return .failure(.cannotPromote)
      case .forced where !promote:
        return .failure(.mustPromote)
      default:
        break
      }
      guard !wouldLeaveKingInCheck(move) else { return .failure(.leavesKingInCheck) }
      return .success(())

    case .drop(let kind, let to):
      guard kind.isHandPiece, hand(for: sideToMove).count(of: kind) > 0 else {
        return .failure(.noPieceInHand)
      }
      guard piece(at: to) == nil else { return .failure(.occupiedSquare) }
      if isDeadRank(kind, color: sideToMove, rank: to.rank) { return .failure(.deadRankDrop) }
      if kind == .pawn && hasUnpromotedPawn(on: to.file, color: sideToMove) {
        return .failure(.nifu)
      }
      guard !wouldLeaveKingInCheck(move) else { return .failure(.leavesKingInCheck) }
      if kind == .pawn, isPawnDropMate(move) { return .failure(.uchifuzume) }
      return .success(())
    }
  }

  public func isLegal(_ move: Move) -> Bool {
    if case .success = validate(move) { return true }
    return false
  }

  public func applying(_ move: Move) throws -> Position {
    switch validate(move) {
    case .success:
      return applyingUnchecked(move)
    case .failure(let error):
      throw error
    }
  }

  public func legalMoves() -> [Move] {
    var moves: [Move] = []
    moves.reserveCapacity(64)
    let forward = sideToMove == .sente ? -1 : 1
    for index in board.indices {
      guard let piece = board[index], piece.color == sideToMove else { continue }
      let from = Square(file: 9 - index % 9, rank: index / 9 + 1)
      for offset in Self.stepDirections(for: piece.kind) {
        let toFile = from.file + offset.file
        let toRank = from.rank + offset.forwardRank * forward
        guard (1...9).contains(toFile), (1...9).contains(toRank) else { continue }
        appendLegalMove(from: from, to: Square(file: toFile, rank: toRank), to: &moves)
      }
      for direction in Self.rayDirections(for: piece.kind) {
        let rankStep = direction.forwardRank * forward
        var file = from.file + direction.file
        var rank = from.rank + rankStep
        while (1...9).contains(file), (1...9).contains(rank) {
          let to = Square(file: file, rank: rank)
          if let target = self.piece(at: to) {
            if target.color != sideToMove, target.kind != .king {
              appendLegalMove(from: from, to: to, to: &moves)
            }
            break
          }
          appendLegalMove(from: from, to: to, to: &moves)
          file += direction.file
          rank += rankStep
        }
      }
    }

    for kind in PieceKind.handKinds where hand(for: sideToMove).count(of: kind) > 0 {
      for file in 1...9 {
        if kind == .pawn && hasUnpromotedPawn(on: file, color: sideToMove) { continue }
        for rank in 1...9 {
          let to = Square(file: file, rank: rank)
          guard piece(at: to) == nil, !isDeadRank(kind, color: sideToMove, rank: rank) else {
            continue
          }
          let move = Move.drop(kind: kind, to: to)
          guard !wouldLeaveKingInCheck(move) else { continue }
          if kind == .pawn, isPawnDropMate(move) { continue }
          moves.append(move)
        }
      }
    }
    return moves
  }

  public func legalDestinations(from: Square) -> [Square] {
    var destinations: [Square] = []
    for move in legalMoves() {
      guard case .normal(let source, let to, _) = move, source == from else { continue }
      if !destinations.contains(to) { destinations.append(to) }
    }
    return destinations
  }

  public func legalDestinations(forHand kind: PieceKind) -> [Square] {
    var destinations: [Square] = []
    for move in legalMoves() {
      guard case .drop(let dropKind, let to) = move, dropKind == kind else { continue }
      destinations.append(to)
    }
    return destinations
  }

  public func promotionOptions(from: Square, to: Square) -> PromotionOptions {
    guard from != to, let piece = piece(at: from), let promoted = piece.kind.promoted else {
      return .unavailable
    }
    guard
      isPromotionZone(piece.color, rank: from.rank) || isPromotionZone(piece.color, rank: to.rank)
    else {
      return .unavailable
    }
    if isDeadRank(promoted.unpromoted, color: piece.color, rank: to.rank) { return .forced }
    return .optional
  }

  public func canDeclareWin(for color: Color) -> Bool {
    guard let king = kingSquare(for: color), isPromotionZone(color, rank: king.rank),
      !isInCheck(for: color)
    else {
      return false
    }

    let pointsToWin = color == .sente ? 28 : 27
    var piecesInZone = 0
    var points = 0
    for index in board.indices {
      guard let piece = board[index], piece.color == color, piece.kind != .king else { continue }
      let square = Square(file: 9 - index % 9, rank: index / 9 + 1)
      guard isPromotionZone(color, rank: square.rank) else { continue }
      piecesInZone += 1
      points += piece.kind.materialPoints
    }
    for kind in PieceKind.handKinds where points < pointsToWin {
      let remaining = pointsToWin - points
      let pointsPerPiece = kind.materialPoints
      let needed = (remaining + pointsPerPiece - 1) / pointsPerPiece
      points += min(hand(for: color).count(of: kind), needed) * pointsPerPiece
    }
    return piecesInZone >= 10 && points >= pointsToWin
  }

  private var sfenWithoutPly: String {
    var result = ""
    result.reserveCapacity(120)
    for rank in 1...9 {
      if rank > 1 { result.append("/") }
      var emptyCount = 0
      for file in stride(from: 9, through: 1, by: -1) {
        guard let piece = piece(at: Square(file: file, rank: rank)) else {
          emptyCount += 1
          continue
        }
        if emptyCount > 0 {
          result.append(String(emptyCount))
          emptyCount = 0
        }
        if piece.kind.isPromoted { result.append("+") }
        let letter = piece.kind.sfenBaseLetter.asciiValue!
        let sfenLetter = piece.color == .sente ? letter : letter + 32
        result.append(Character(UnicodeScalar(UInt32(sfenLetter))!))
      }
      if emptyCount > 0 { result.append(String(emptyCount)) }
    }
    result.append(" ")
    result.append(sideToMove.sfenMarker)
    result.append(" ")
    if senteHand.isEmpty && goteHand.isEmpty {
      result.append("-")
    } else {
      appendHand(senteHand, color: .sente, to: &result)
      appendHand(goteHand, color: .gote, to: &result)
    }
    return result
  }

  private func appendHand(_ hand: Hand, color: Color, to result: inout String) {
    for kind in PieceKind.handKinds {
      let count = hand.count(of: kind)
      guard count > 0 else { continue }
      if count > 1 { result.append(String(count)) }
      let letter = kind.sfenBaseLetter.asciiValue!
      let sfenLetter = color == .sente ? letter : letter + 32
      result.append(Character(UnicodeScalar(UInt32(sfenLetter))!))
    }
  }

  private func appendLegalMove(from: Square, to: Square, to moves: inout [Move]) {
    if let target = piece(at: to) {
      if target.color == sideToMove || target.kind == .king { return }
      if hand(for: sideToMove).count(of: target.kind.unpromoted) == Int.max { return }
    }
    switch promotionOptions(from: from, to: to) {
    case .unavailable:
      let move = Move.normal(from: from, to: to, promote: false)
      if !wouldLeaveKingInCheck(move) { moves.append(move) }
    case .optional:
      let unpromoted = Move.normal(from: from, to: to, promote: false)
      if !wouldLeaveKingInCheck(unpromoted) { moves.append(unpromoted) }
      let promoted = Move.normal(from: from, to: to, promote: true)
      if !wouldLeaveKingInCheck(promoted) { moves.append(promoted) }
    case .forced:
      let move = Move.normal(from: from, to: to, promote: true)
      if !wouldLeaveKingInCheck(move) { moves.append(move) }
    }
  }

  private func applyingUnchecked(_ move: Move) -> Position {
    var next = self
    switch move {
    case .normal(let from, let to, let promote):
      let movingPiece = board[from.index]!
      if let captured = board[to.index] {
        next.addToHand(captured.kind.unpromoted, color: sideToMove)
      }
      next.board[from.index] = nil
      next.board[to.index] = Piece(
        kind: promote ? movingPiece.kind.promoted! : movingPiece.kind, color: sideToMove)
    case .drop(let kind, let to):
      next.removeFromHand(kind, color: sideToMove)
      next.board[to.index] = Piece(kind: kind, color: sideToMove)
    }
    next.sideToMove = sideToMove.opponent
    next.ply += 1
    return next
  }

  private mutating func addToHand(_ kind: PieceKind, color: Color) {
    if color == .sente {
      senteHand.add(kind)
    } else {
      goteHand.add(kind)
    }
  }

  private mutating func removeFromHand(_ kind: PieceKind, color: Color) {
    if color == .sente {
      senteHand.remove(kind)
    } else {
      goteHand.remove(kind)
    }
  }

  private func wouldLeaveKingInCheck(_ move: Move) -> Bool {
    let king: Square
    if case .normal(let from, let to, _) = move, piece(at: from)?.kind == .king {
      king = to
    } else if let currentKing = kingSquare(for: sideToMove) {
      king = currentKing
    } else {
      return false
    }
    return isSquareAttacked(king, by: sideToMove.opponent, after: move)
  }

  private func isPawnDropMate(_ move: Move) -> Bool {
    guard let opposingKing = kingSquare(for: sideToMove.opponent),
      isSquareAttacked(opposingKing, by: sideToMove, after: move)
    else {
      return false
    }
    return applyingUnchecked(move).isCheckmate
  }

  private func isSquareAttacked(_ target: Square, by attacker: Color, after move: Move?) -> Bool {
    for index in board.indices {
      let from = Square(file: 9 - index % 9, rank: index / 9 + 1)
      guard let piece = piece(at: from, after: move), piece.color == attacker else { continue }
      if isMovementLegal(from: from, to: target, kind: piece.kind, color: attacker, after: move) {
        return true
      }
    }
    return false
  }

  private func piece(at square: Square, after move: Move?) -> Piece? {
    guard let move else { return piece(at: square) }
    switch move {
    case .normal(let from, let to, let promote):
      if square == from { return nil }
      if square == to {
        guard let original = piece(at: from) else { return nil }
        return Piece(kind: promote ? original.kind.promoted! : original.kind, color: original.color)
      }
    case .drop(let kind, let to):
      if square == to { return Piece(kind: kind, color: sideToMove) }
    }
    return piece(at: square)
  }

  private func isMovementLegal(
    from: Square, to: Square, kind: PieceKind, color: Color, after move: Move?
  ) -> Bool {
    let fileDelta = to.file - from.file
    let rankDelta = (to.rank - from.rank) * (color == .sente ? -1 : 1)
    if fileDelta == 0 && rankDelta == 0 { return false }
    let steps = Self.stepDirections(for: kind)
    if steps.contains(where: { $0.file == fileDelta && $0.forwardRank == rankDelta }) {
      return true
    }

    let rays = Self.rayDirections(for: kind)
    let directionFile = fileDelta == 0 ? 0 : fileDelta > 0 ? 1 : -1
    let directionRank = rankDelta == 0 ? 0 : rankDelta > 0 ? 1 : -1
    guard rays.contains(where: { $0.file == directionFile && $0.forwardRank == directionRank })
    else { return false }
    let distance = max(abs(fileDelta), abs(rankDelta))
    guard abs(fileDelta) == 0 || abs(rankDelta) == 0 || abs(fileDelta) == abs(rankDelta) else {
      return false
    }
    let fileStep = directionFile
    let boardRankStep = rankDelta * (color == .sente ? -1 : 1) / distance
    if distance > 1 {
      for step in 1..<distance {
        let square = Square(
          file: from.file + fileStep * step, rank: from.rank + boardRankStep * step)
        if piece(at: square, after: move) != nil { return false }
      }
    }
    return true
  }

  private func kingSquare(for color: Color) -> Square? {
    for index in board.indices {
      guard let piece = board[index], piece.kind == .king, piece.color == color else { continue }
      return Square(file: 9 - index % 9, rank: index / 9 + 1)
    }
    return nil
  }

  private func hasUnpromotedPawn(on file: Int, color: Color) -> Bool {
    for rank in 1...9 {
      if let piece = piece(at: Square(file: file, rank: rank)), piece.color == color,
        piece.kind == .pawn
      {
        return true
      }
    }
    return false
  }

  private func isDeadRank(_ kind: PieceKind, color: Color, rank: Int) -> Bool {
    switch kind {
    case .pawn, .lance:
      return color == .sente ? rank == 1 : rank == 9
    case .knight:
      return color == .sente ? rank <= 2 : rank >= 8
    default:
      return false
    }
  }

  private func isPromotionZone(_ color: Color, rank: Int) -> Bool {
    color == .sente ? rank <= 3 : rank >= 7
  }

  private static func stepDirections(for kind: PieceKind) -> [Offset] {
    switch kind {
    case .pawn: pawnSteps
    case .lance: []
    case .knight: knightSteps
    case .silver: silverSteps
    case .gold, .promotedPawn, .promotedLance, .promotedKnight, .promotedSilver: goldSteps
    case .king: kingSteps
    case .bishop, .rook: []
    case .horse: horseSteps
    case .dragon: dragonSteps
    }
  }

  private static func rayDirections(for kind: PieceKind) -> [Offset] {
    switch kind {
    case .lance: lanceRays
    case .bishop, .horse: bishopRays
    case .rook, .dragon: rookRays
    default: []
    }
  }
}
