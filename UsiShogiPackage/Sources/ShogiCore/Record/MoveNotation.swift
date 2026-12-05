import Foundation

/// Japanese kifu notation (▲７六歩 / △同　銀 / ▲２二角成 / ▲５五角打) for display,
/// following the Japan Shogi Association rules, including 右・左・上・引・寄・直
/// disambiguation when several pieces of the same kind can reach the destination.
///
/// `KIFFormat` writes game records through the same core so the notation is implemented once.
public enum MoveNotation {
  /// Display notation of `move` played in `position` (the position before the move).
  /// `previousTo` is the destination of the immediately preceding move, used for 同.
  public static func displayText(_ move: Move, in position: Position, previousTo: Square?)
    -> String
  {
    let pieceColor: Color? =
      switch move {
      case .normal(let from, _, _): position.piece(at: from)?.color
      case .drop: position.sideToMove
      }
    let marker = pieceColor == .gote ? "△" : "▲"
    return marker + bodyText(move, in: position, previousTo: previousTo, disambiguate: true)
  }

  /// Converts a USI principal variation into display notation, stepping `position` move by move.
  /// Stops at the first move that does not parse or is not legal.
  public static func displayLine(pv: [String], from position: Position, previousTo: Square?)
    -> [String]
  {
    var position = position
    var previousTo = previousTo
    var result: [String] = []
    for text in pv {
      guard let move = try? Move(usi: text), position.isLegal(move),
        let next = try? position.applying(move)
      else { break }
      result.append(displayText(move, in: position, previousTo: previousTo))
      previousTo = move.destination
      position = next
    }
    return result
  }

  /// The notation without the ▲/△ side marker, shared with `KIFFormat`.
  /// `disambiguate` adds 右・左・上・引・寄・直 when several same-kind pieces can reach the target.
  static func bodyText(
    _ move: Move, in position: Position, previousTo: Square?, disambiguate: Bool
  ) -> String {
    switch move {
    case .drop(let kind, let to):
      return squareText(to) + Notation.moveName(kind) + "打"
    case .normal(let from, let to, let promote):
      guard let piece = position.piece(at: from) else { return move.usi }
      var text = previousTo == to ? "同　" : squareText(to)
      text += Notation.moveName(piece.kind)
      if disambiguate {
        text += disambiguation(
          kind: piece.kind, color: piece.color, from: from, to: to, promote: promote, in: position)
      }
      if promote {
        text += "成"
      } else if position.promotionOptions(from: from, to: to) == .optional {
        text += "不成"
      }
      return text
    }
  }

  static func squareText(_ square: Square) -> String {
    "\(Notation.fileDigits[square.file - 1])\(Notation.rankKanji[square.rank - 1])"
  }

  // MARK: - Disambiguation

  /// Forward is toward the opponent: decreasing rank for sente, increasing for gote.
  private static func forwardness(color: Color, from: Square, to: Square) -> Int {
    color == .sente ? from.rank - to.rank : to.rank - from.rank
  }

  /// Right is the smaller file for sente and the larger file for gote (mover's perspective).
  /// Returns 1 when `file` is to the right of `reference`, -1 to the left, 0 when equal.
  private static func rightness(color: Color, file: Int, reference: Int) -> Int {
    let raw = reference - file  // positive: smaller file = sente's right
    let signed = color == .sente ? raw : -raw
    return signed.signum()
  }

  private enum Action: String {
    case advance = "上"
    case sideways = "寄"
    case retreat = "引"
  }

  private static func action(color: Color, from: Square, to: Square) -> Action {
    let forward = forwardness(color: color, from: from, to: to)
    if forward > 0 { return .advance }
    if forward < 0 { return .retreat }
    return .sideways
  }

  private static var isGoldLike: Set<PieceKind> {
    [.silver, .gold, .promotedPawn, .promotedLance, .promotedKnight, .promotedSilver]
  }

  private static var isLongRange: Set<PieceKind> {
    [.rook, .bishop, .dragon, .horse]
  }

  private static func disambiguation(
    kind: PieceKind, color: Color, from: Square, to: Square, promote: Bool, in position: Position
  ) -> String {
    // Pieces of the same kind and color that could perform the same move (same promotion outcome).
    var others: [Square] = []
    for file in 1...9 {
      for rank in 1...9 {
        let square = Square(file: file, rank: rank)
        // Competing pieces are counted by geometric reachability, as in established kifu
        // software: a pinned piece still forces disambiguation even though it cannot legally move.
        guard square != from, let piece = position.piece(at: square),
          piece.kind == kind, piece.color == color,
          position.isMovementLegal(from: square, to: to, kind: kind, color: color, after: nil)
        else { continue }
        // The competitor must be able to produce the same promotion outcome.
        let options = position.promotionOptions(from: square, to: to)
        guard promote ? options != .unavailable : options != .forced else { continue }
        others.append(square)
      }
    }
    guard !others.isEmpty else { return "" }

    if isLongRange.contains(kind) {
      // At most two pieces ever compete; 右・左 compares the pieces with each other, never 直.
      guard let other = others.first else { return "" }
      let mine = action(color: color, from: from, to: to)
      if others.allSatisfy({ action(color: color, from: $0, to: to) != mine }) {
        return mine.rawValue
      }
      return rightness(color: color, file: from.file, reference: other.file) > 0 ? "右" : "左"
    }

    let mine = action(color: color, from: from, to: to)
    let sameAction = others.contains { action(color: color, from: $0, to: to) == mine }
    if !sameAction { return mine.rawValue }

    // 直: a gold-like piece moving straight forward, used only when 上 alone is ambiguous.
    let straight = from.file == to.file && forwardness(color: color, from: from, to: to) > 0
    if straight, isGoldLike.contains(kind) { return "直" }

    let side = rightness(color: color, file: from.file, reference: to.file)
    let sameSide = others.contains {
      rightness(color: color, file: $0.file, reference: to.file) == side
    }
    let sideText = side > 0 ? "右" : side < 0 ? "左" : ""
    if sideText.isEmpty { return mine.rawValue }
    return sameSide ? sideText + mine.rawValue : sideText
  }
}

extension Move {
  /// Destination square for both normal moves and drops.
  public var destination: Square {
    switch self {
    case .normal(_, let to, _): return to
    case .drop(_, let to): return to
    }
  }
}
