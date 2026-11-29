public enum Color: String, CaseIterable, Hashable, Sendable {
  case sente
  case gote

  public var opponent: Color { self == .sente ? .gote : .sente }

  var sfenMarker: Character { self == .sente ? "b" : "w" }
}

public enum PieceKind: String, CaseIterable, Hashable, Sendable {
  case pawn
  case lance
  case knight
  case silver
  case gold
  case bishop
  case rook
  case king
  case promotedPawn
  case promotedLance
  case promotedKnight
  case promotedSilver
  case horse
  case dragon

  public static let handKinds: [PieceKind] = [
    .rook, .bishop, .gold, .silver, .knight, .lance, .pawn,
  ]

  public var isPromoted: Bool {
    switch self {
    case .promotedPawn, .promotedLance, .promotedKnight, .promotedSilver, .horse, .dragon:
      true
    default:
      false
    }
  }

  public var unpromoted: PieceKind {
    switch self {
    case .promotedPawn: .pawn
    case .promotedLance: .lance
    case .promotedKnight: .knight
    case .promotedSilver: .silver
    case .horse: .bishop
    case .dragon: .rook
    default: self
    }
  }

  public var promoted: PieceKind? {
    switch self {
    case .pawn: .promotedPawn
    case .lance: .promotedLance
    case .knight: .promotedKnight
    case .silver: .promotedSilver
    case .bishop: .horse
    case .rook: .dragon
    default: nil
    }
  }

  public var isHandPiece: Bool {
    !isPromoted && self != .king
  }

  public var materialPoints: Int {
    switch unpromoted {
    case .bishop, .rook: 5
    case .king: 0
    default: 1
    }
  }

  var sfenBaseLetter: Character {
    switch unpromoted {
    case .pawn: "P"
    case .lance: "L"
    case .knight: "N"
    case .silver: "S"
    case .gold: "G"
    case .bishop: "B"
    case .rook: "R"
    case .king: "K"
    default: preconditionFailure("A promoted piece must have an unpromoted base kind")
    }
  }

  static func parse(sfenLetter: UInt8, promoted: Bool) -> PieceKind? {
    let letter = sfenLetter >= 97 && sfenLetter <= 122 ? sfenLetter - 32 : sfenLetter
    let base: PieceKind
    switch letter {
    case 80: base = .pawn
    case 76: base = .lance
    case 78: base = .knight
    case 83: base = .silver
    case 71: base = .gold
    case 66: base = .bishop
    case 82: base = .rook
    case 75: base = .king
    default: return nil
    }
    guard promoted else { return base }
    return base.promoted
  }

  static func handPiece(sfenLetter: UInt8) -> (kind: PieceKind, color: Color)? {
    let color: Color = sfenLetter >= 97 && sfenLetter <= 122 ? .gote : .sente
    guard let kind = parse(sfenLetter: sfenLetter, promoted: false), kind.isHandPiece else {
      return nil
    }
    return (kind, color)
  }

  static func handPiece(usiLetter: UInt8) -> PieceKind? {
    guard usiLetter >= 65 && usiLetter <= 90 else { return nil }
    return parse(sfenLetter: usiLetter, promoted: false).flatMap { $0.isHandPiece ? $0 : nil }
  }
}

public struct Piece: Hashable, Sendable {
  public let kind: PieceKind
  public let color: Color

  public init(kind: PieceKind, color: Color) {
    self.kind = kind
    self.color = color
  }
}

public struct Square: Hashable, Sendable, CustomStringConvertible {
  public let file: Int
  public let rank: Int

  public init(file: Int, rank: Int) {
    precondition(
      (1...9).contains(file) && (1...9).contains(rank),
      "Shogi squares use files and ranks 1 through 9")
    self.file = file
    self.rank = rank
  }

  public init?(usi: String) {
    let bytes = Array(usi.utf8)
    guard bytes.count == 2 else { return nil }
    self.init(fileByte: bytes[0], rankByte: bytes[1])
  }

  init?(fileByte: UInt8, rankByte: UInt8) {
    guard (49...57).contains(fileByte), (97...105).contains(rankByte) else { return nil }
    self.file = Int(fileByte - 48)
    self.rank = Int(rankByte - 96)
  }

  public var usi: String {
    let rankLetter = UnicodeScalar(UInt32(96 + rank))!
    return "\(file)\(Character(rankLetter))"
  }

  public var description: String { usi }

  var index: Int { (rank - 1) * 9 + (9 - file) }
}

public struct Hand: Hashable, Sendable {
  private var pawnCount: Int
  private var lanceCount: Int
  private var knightCount: Int
  private var silverCount: Int
  private var goldCount: Int
  private var bishopCount: Int
  private var rookCount: Int

  public init(
    pawn: Int = 0,
    lance: Int = 0,
    knight: Int = 0,
    silver: Int = 0,
    gold: Int = 0,
    bishop: Int = 0,
    rook: Int = 0
  ) {
    precondition(
      pawn >= 0 && lance >= 0 && knight >= 0 && silver >= 0 && gold >= 0 && bishop >= 0 && rook >= 0
    )
    self.pawnCount = pawn
    self.lanceCount = lance
    self.knightCount = knight
    self.silverCount = silver
    self.goldCount = gold
    self.bishopCount = bishop
    self.rookCount = rook
  }

  public var isEmpty: Bool {
    pawnCount == 0 && lanceCount == 0 && knightCount == 0 && silverCount == 0 && goldCount == 0
      && bishopCount == 0 && rookCount == 0
  }

  public func count(of kind: PieceKind) -> Int {
    switch kind {
    case .pawn: pawnCount
    case .lance: lanceCount
    case .knight: knightCount
    case .silver: silverCount
    case .gold: goldCount
    case .bishop: bishopCount
    case .rook: rookCount
    default: 0
    }
  }

  mutating func add(_ kind: PieceKind, count: Int = 1) {
    precondition(kind.isHandPiece && count >= 0)
    let (newCount, overflow) = self.count(of: kind).addingReportingOverflow(count)
    precondition(!overflow)
    setCount(kind, to: newCount)
  }

  mutating func remove(_ kind: PieceKind, count: Int = 1) {
    precondition(kind.isHandPiece && count >= 0 && self.count(of: kind) >= count)
    setCount(kind, to: self.count(of: kind) - count)
  }

  private mutating func setCount(_ kind: PieceKind, to count: Int) {
    switch kind {
    case .pawn: pawnCount = count
    case .lance: lanceCount = count
    case .knight: knightCount = count
    case .silver: silverCount = count
    case .gold: goldCount = count
    case .bishop: bishopCount = count
    case .rook: rookCount = count
    default: preconditionFailure("Only unpromoted non-king pieces belong in hand")
    }
  }
}

public enum PromotionOptions: Sendable, Equatable {
  case unavailable
  case optional
  case forced
}

public enum MoveError: Error, Sendable, Equatable {
  case invalidUSI
  case emptySource
  case notYourPiece
  case noPieceInHand
  case occupiedSquare
  case nifu
  case deadRankDrop
  case mustPromote
  case cannotPromote
  case illegalMovement
  case leavesKingInCheck
  case cannotCaptureKing
  case uchifuzume
  case handOverflow
}

public enum SFENError: Error, Sendable, Equatable {
  case invalidFieldCount
  case invalidBoard
  case invalidSideToMove
  case invalidHand
  case invalidPly
}

public enum Move: Hashable, Sendable {
  case normal(from: Square, to: Square, promote: Bool)
  case drop(kind: PieceKind, to: Square)

  public init(usi: String) throws {
    let bytes = Array(usi.utf8)
    if bytes.count == 4, bytes[1] == 42,
      let kind = PieceKind.handPiece(usiLetter: bytes[0]),
      let to = Square(fileByte: bytes[2], rankByte: bytes[3])
    {
      self = .drop(kind: kind, to: to)
      return
    }

    if bytes.count == 4 || bytes.count == 5,
      let from = Square(fileByte: bytes[0], rankByte: bytes[1]),
      let to = Square(fileByte: bytes[2], rankByte: bytes[3]),
      bytes.count == 4 || bytes[4] == 43
    {
      self = .normal(from: from, to: to, promote: bytes.count == 5)
      return
    }
    throw MoveError.invalidUSI
  }

  public var usi: String {
    switch self {
    case .normal(let from, let to, let promote):
      "\(from.usi)\(to.usi)\(promote ? "+" : "")"
    case .drop(let kind, let to):
      "\(kind.sfenBaseLetter)*\(to.usi)"
    }
  }
}
