import Foundation

/// CSA standard record format: reads V2.2 and V3.0, writes V3.0 (main line and times only).
public enum CSAFormat {
  private static let pieceCodes: [(String, PieceKind)] = [
    ("FU", .pawn), ("KY", .lance), ("KE", .knight), ("GI", .silver), ("KI", .gold),
    ("KA", .bishop), ("HI", .rook), ("OU", .king), ("TO", .promotedPawn),
    ("NY", .promotedLance), ("NK", .promotedKnight), ("NG", .promotedSilver), ("UM", .horse),
    ("RY", .dragon),
  ]

  /// CSA `$` keys and their KIF header names, so metadata survives KIF <-> CSA conversion.
  private static let metadataKeys: [(csa: String, kif: String)] = [
    ("EVENT", "棋戦"), ("SITE", "場所"), ("START_TIME", "開始日時"), ("END_TIME", "終了日時"),
    ("TIME_LIMIT", "持ち時間"), ("OPENING", "戦型"),
  ]

  private static func kind(_ code: Substring) -> PieceKind? {
    pieceCodes.first { $0.0 == code }?.1
  }

  private static func code(_ kind: PieceKind) -> String {
    pieceCodes.first { $0.1 == kind }!.0
  }

  private static func special(_ code: Substring, sideToMove: Color) -> RecordSpecial? {
    switch code {
    case "TORYO": .resign
    case "CHUDAN": .interrupt
    case "SENNICHITE": .repetitionDraw
    case "JISHOGI", "MAX_MOVES": .impasse
    case "TIME_UP": .timeUp
    case "ILLEGAL_MOVE": .illegalLoss
    case "+ILLEGAL_ACTION": sideToMove == .sente ? .illegalLoss : .illegalWin
    case "-ILLEGAL_ACTION": sideToMove == .gote ? .illegalLoss : .illegalWin
    case "KACHI": .enteringKingWin
    case "TSUMI": .mate
    case "FUZUMI": .noMate
    case "HIKIWAKE": .draw
    default: nil
    }
  }

  private static func code(_ special: RecordSpecial, sideToMove: Color) -> String? {
    switch special {
    case .resign: "TORYO"
    case .interrupt: "CHUDAN"
    case .repetitionDraw: "SENNICHITE"
    case .impasse: "JISHOGI"
    case .timeUp: "TIME_UP"
    case .illegalLoss: "ILLEGAL_MOVE"
    case .illegalWin: sideToMove == .sente ? "-ILLEGAL_ACTION" : "+ILLEGAL_ACTION"
    case .enteringKingWin: "KACHI"
    case .mate: "TSUMI"
    case .noMate: "FUZUMI"
    case .draw: "HIKIWAKE"
    case .sealedMove: nil
    }
  }

  // MARK: - Reading

  public static func parse(_ text: String) throws -> GameRecord {
    var parser = Parser()
    for (index, line) in RecordText.lines(text).enumerated() {
      try parser.consume(line.trimmingCharacters(in: .whitespaces), lineNumber: index + 1)
    }
    parser.start(sideToMove: .sente)
    return parser.record!
  }

  private struct Parser {
    var metadata: [RecordMetadataEntry] = []
    var board: [Square: Piece]?
    var senteHand = Hand()
    var goteHand = Hand()
    var record: GameRecord?
    var current = GameRecord.rootID

    mutating func start(sideToMove: Color) {
      guard record == nil else { return }
      let position =
        board.map {
          Position(board: $0, senteHand: senteHand, goteHand: goteHand, sideToMove: sideToMove)
        } ?? .startpos
      record = GameRecord(initialPosition: position)
      record!.metadata = metadata
    }

    mutating func consume(_ line: String, lineNumber: Int) throws {
      if line.hasPrefix("'") {
        if line.hasPrefix("'*"), record != nil {
          let text = String(line.dropFirst(2))
          let existing = record![current].comment
          record!.setComment(existing.isEmpty ? text : existing + "\n" + text, at: current)
        }
        return
      }
      for statement in line.split(separator: ",") {
        try consumeStatement(
          statement.trimmingCharacters(in: .whitespaces), lineNumber: lineNumber)
      }
    }

    mutating func consumeStatement(_ statement: String, lineNumber: Int) throws {
      let invalid = RecordParseError(line: lineNumber, reason: .invalidMoveText(statement))
      guard let head = statement.first else { return }
      switch head {
      case "V":
        return
      case "N":
        let key = statement.dropFirst().first == "+" ? "先手" : "後手"
        metadata.append(RecordMetadataEntry(key: key, value: String(statement.dropFirst(2))))
      case "$":
        guard let colon = statement.firstIndex(of: ":") else { throw invalid }
        let key = String(statement[statement.index(after: statement.startIndex)..<colon])
        metadata.append(
          RecordMetadataEntry(
            key: metadataKeys.first { $0.csa == key }?.kif ?? key,
            value: String(statement[statement.index(after: colon)...])))
      case "P":
        guard record == nil else { throw invalid }
        try consumePositionLine(statement, lineNumber: lineNumber)
      case "+", "-":
        start(sideToMove: head == "+" ? .sente : .gote)
        guard statement.count > 1 else { return }
        guard record![current].position.sideToMove == (head == "+" ? .sente : .gote) else {
          throw invalid
        }
        let move = try parseMove(statement, invalid: invalid)
        try append(.move(move), text: statement, lineNumber: lineNumber)
      case "T":
        guard record != nil, current != GameRecord.rootID,
          let (seconds, milliseconds) = parseTime(statement.dropFirst())
        else { throw invalid }
        record!.setTimeSpent(seconds, milliseconds: milliseconds, at: current)
      case "%":
        start(sideToMove: .sente)
        let side = record![current].position.sideToMove
        guard let special = special(statement.dropFirst(), sideToMove: side) else { return }
        try append(.special(special), text: statement, lineNumber: lineNumber)
      default:
        throw invalid
      }
    }

    private func parseTime(_ text: Substring) -> (Int, Int)? {
      let parts = text.split(separator: ".", omittingEmptySubsequences: false)
      guard parts.count == 1 || parts.count == 2, let seconds = Int(parts[0]), seconds >= 0
      else { return nil }
      guard parts.count == 2 else { return (seconds, 0) }
      let digits = parts[1]
      guard (1...3).contains(digits.count),
        digits.allSatisfy({ $0.isASCII && $0.isNumber }), let fraction = Int(digits)
      else { return nil }
      return (seconds, fraction * (digits.count == 1 ? 100 : digits.count == 2 ? 10 : 1))
    }

    mutating func append(_ move: RecordMove, text: String, lineNumber: Int) throws {
      do {
        current = try record!.append(move, to: current)
      } catch RecordError.moveAfterSpecial {
        throw RecordParseError(line: lineNumber, reason: .moveAfterSpecial)
      } catch RecordError.illegalMove(_, let error) {
        throw RecordParseError(line: lineNumber, reason: .illegalMove(text, error))
      }
    }

    mutating func consumePositionLine(_ statement: String, lineNumber: Int) throws {
      let invalidBoard = RecordParseError(line: lineNumber, reason: .invalidBoard)
      let body = Array(statement.dropFirst())
      guard let marker = body.first else { throw invalidBoard }
      if marker == "I" {
        var pieces = startposPieces()
        var rest = body.dropFirst()
        while rest.count >= 4 {
          guard let file = rest[rest.startIndex].wholeNumberValue,
            let rank = rest[rest.startIndex + 1].wholeNumberValue,
            (1...9).contains(file), (1...9).contains(rank),
            let kind = kind(Substring(String(rest[rest.startIndex + 2...rest.startIndex + 3]))),
            pieces[Square(file: file, rank: rank)]?.kind == kind
          else { throw invalidBoard }
          pieces[Square(file: file, rank: rank)] = nil
          rest = rest.dropFirst(4)
        }
        guard rest.isEmpty else { throw invalidBoard }
        board = pieces
        return
      }
      if let rank = marker.wholeNumberValue {
        // Writers and trimming readers often drop the trailing blank of a final empty cell (" * ").
        var cells = Array(body.dropFirst())
        if cells.count < 27 { cells += Array(repeating: " ", count: 27 - cells.count) }
        guard (1...9).contains(rank), cells.count == 27 else { throw invalidBoard }
        var pieces = board ?? [:]
        for column in 0..<9 {
          let start = cells.startIndex + column * 3
          let cell = cells[start..<start + 3]
          let square = Square(file: 9 - column, rank: rank)
          if cell.first == " " && cell.dropFirst().first == "*" {
            pieces[square] = nil
            continue
          }
          guard let color = color(cell.first), let kind = kind(Substring(String(cell.dropFirst())))
          else { throw invalidBoard }
          pieces[square] = Piece(kind: kind, color: color)
        }
        board = pieces
        return
      }
      guard let color = color(marker) else { throw invalidBoard }
      var pieces = board ?? [:]
      var rest = body.dropFirst()
      while rest.count >= 4 {
        let start = rest.startIndex
        let code = Substring(String(rest[start + 2...start + 3]))
        guard let file = rest[start].wholeNumberValue, let rank = rest[start + 1].wholeNumberValue
        else { throw invalidBoard }
        if file == 0 && rank == 0 {
          if code == "AL" {
            addRemainingPieces(to: color, board: pieces)
          } else {
            guard let kind = kind(code), kind.isHandPiece else { throw invalidBoard }
            if color == .sente { senteHand.add(kind) } else { goteHand.add(kind) }
          }
        } else {
          guard let kind = kind(code), (1...9).contains(file), (1...9).contains(rank) else {
            throw invalidBoard
          }
          pieces[Square(file: file, rank: rank)] = Piece(kind: kind, color: color)
        }
        rest = rest.dropFirst(4)
      }
      guard rest.isEmpty else { throw invalidBoard }
      board = pieces
    }

    func color(_ character: Character?) -> Color? {
      switch character {
      case "+": .sente
      case "-": .gote
      default: nil
      }
    }

    func startposPieces() -> [Square: Piece] {
      var pieces: [Square: Piece] = [:]
      let position = Position.startpos
      for file in 1...9 {
        for rank in 1...9 {
          let square = Square(file: file, rank: rank)
          if let piece = position.piece(at: square) { pieces[square] = piece }
        }
      }
      return pieces
    }

    /// `00AL`: every piece not on the board or in the other hand goes to `color`'s hand.
    mutating func addRemainingPieces(to color: Color, board: [Square: Piece]) {
      let totals: [PieceKind: Int] = [
        .pawn: 18, .lance: 4, .knight: 4, .silver: 4, .gold: 4, .bishop: 2, .rook: 2,
      ]
      for (kind, total) in totals {
        let used =
          board.values.filter { $0.kind.unpromoted == kind }.count
          + senteHand.count(of: kind) + goteHand.count(of: kind)
        guard used < total else { continue }
        if color == .sente {
          senteHand.add(kind, count: total - used)
        } else {
          goteHand.add(kind, count: total - used)
        }
      }
    }

    func parseMove(_ statement: String, invalid: RecordParseError) throws -> Move {
      let characters = Array(statement)
      guard characters.count == 7,
        let fromFile = characters[1].wholeNumberValue,
        let fromRank = characters[2].wholeNumberValue,
        let toFile = characters[3].wholeNumberValue, let toRank = characters[4].wholeNumberValue,
        (1...9).contains(toFile), (1...9).contains(toRank),
        let kind = kind(Substring(String(characters[5...6])))
      else { throw invalid }
      let to = Square(file: toFile, rank: toRank)
      if fromFile == 0 && fromRank == 0 { return .drop(kind: kind, to: to) }
      guard (1...9).contains(fromFile), (1...9).contains(fromRank) else { throw invalid }
      let from = Square(file: fromFile, rank: fromRank)
      guard let moving = record![current].position.piece(at: from)?.kind else { throw invalid }
      guard moving == kind || moving.promoted == kind else { throw invalid }
      return .normal(from: from, to: to, promote: moving != kind)
    }
  }

  // MARK: - Writing

  /// Writes CSA V3.0. Only the main line and move times are kept; see `GameRecord.csaDropsContent`.
  public static func write(_ record: GameRecord) -> String {
    var output = "'CSA encoding=UTF-8\nV3.0\n"
    for entry in record.metadata {
      switch entry.key {
      case "先手", "下手": output += "N+\(entry.value)\n"
      case "後手", "上手": output += "N-\(entry.value)\n"
      default:
        if let key = metadataKeys.first(where: { $0.kif == entry.key })?.csa {
          output += "$\(key):\(entry.value)\n"
        }
      }
    }
    let initial = record.initialPosition
    if initial.sfen == Position.startpos.sfen {
      output += "PI\n"
    } else {
      for rank in 1...9 {
        output += "P\(rank)"
        for file in stride(from: 9, through: 1, by: -1) {
          if let piece = initial.piece(at: Square(file: file, rank: rank)) {
            output += (piece.color == .sente ? "+" : "-") + code(piece.kind)
          } else {
            output += " * "
          }
        }
        output += "\n"
      }
      for color in [Color.sente, .gote] {
        let hand = initial.hand(for: color)
        guard !hand.isEmpty else { continue }
        output += color == .sente ? "P+" : "P-"
        for kind in PieceKind.handKinds {
          output += String(repeating: "00" + code(kind), count: hand.count(of: kind))
        }
        output += "\n"
      }
    }
    output += initial.sideToMove == .sente ? "+\n" : "-\n"
    for id in record.mainline.dropFirst() {
      let node = record[id]
      let before = record[node.parent!].position
      switch node.move! {
      case .move(let move):
        output += (before.sideToMove == .sente ? "+" : "-") + moveCode(move, before: before) + "\n"
      case .special(let special):
        guard let code = code(special, sideToMove: before.sideToMove) else { continue }
        output += "%\(code)\n"
      }
      if let seconds = node.timeSpent {
        output += "T\(seconds)"
        if node.timeFractionMilliseconds > 0 {
          let digits = String(node.timeFractionMilliseconds + 1000).dropFirst()
          output += ".\(digits)"
        }
        output += "\n"
      }
    }
    return output
  }

  private static func moveCode(_ move: Move, before: Position) -> String {
    switch move {
    case .drop(let kind, let to):
      return "00\(to.file)\(to.rank)\(code(kind))"
    case .normal(let from, let to, let promote):
      let kind = before.piece(at: from)!.kind
      return "\(from.file)\(from.rank)\(to.file)\(to.rank)\(code(promote ? kind.promoted! : kind))"
    }
  }
}
