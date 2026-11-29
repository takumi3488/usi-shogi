import Foundation

/// KIF / KIFU (Kakinoki) reading and writing, including BOD boards and 変化 variations.
public enum KIFFormat {
  private static let moveSectionHeader = "手数----指手---------消費時間--"

  // MARK: - Reading

  public static func parse(_ text: String) throws -> GameRecord {
    var parser = Parser()
    for (index, line) in RecordText.lines(text).enumerated() {
      try parser.consume(line, lineNumber: index + 1)
    }
    return try parser.finish()
  }

  private struct Parser {
    var metadata: [RecordMetadataEntry] = []
    var handicap: Position?
    var boardRows: [[Piece?]] = []
    var senteHand = Hand()
    var goteHand = Hand()
    var sideToMove: Color?
    var record: GameRecord?
    /// Lines parsed so far, each as node ids in ply order; used to resolve 変化 branch points.
    var lines: [[RecordNode.ID]] = []
    var current = GameRecord.rootID
    var pendingVariationPly: Int?
    /// Nodes that already received a comment line, so a leading empty `*` line is kept.
    var commented: Set<RecordNode.ID> = []

    mutating func consume(_ raw: Substring, lineNumber: Int) throws {
      let line = raw.trimmingCharacters(in: .whitespaces)
      if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("まで") { return }
      if line.hasPrefix("*") {
        try start(lineNumber)
        let text = String(raw.drop { $0.isWhitespace }.dropFirst())
        let existing = record![current].comment
        record!.setComment(commented.contains(current) ? existing + "\n" + text : text, at: current)
        commented.insert(current)
        return
      }
      if line.hasPrefix("&") {
        try start(lineNumber)
        record!.setBookmark(String(line.dropFirst()), at: current)
        return
      }
      if line.hasPrefix("変化") {
        try start(lineNumber)
        let digits = line.drop { !$0.isNumber }.prefix { $0.isNumber }
        guard let ply = Int(digits), ply > 0 else {
          throw RecordParseError(line: lineNumber, reason: .invalidMoveText(line))
        }
        pendingVariationPly = ply
        return
      }
      if line.hasPrefix("手数") && line.contains("指手") {
        try start(lineNumber)
        return
      }
      if let first = line.first, first.isASCII, first.isNumber {
        try consumeMove(line, lineNumber: lineNumber)
        return
      }
      guard record == nil else {
        throw RecordParseError(line: lineNumber, reason: .invalidMoveText(line))
      }
      try consumeHeader(line, raw: raw, lineNumber: lineNumber)
    }

    mutating func consumeHeader(_ line: String, raw: Substring, lineNumber: Int) throws {
      if line.hasPrefix("|") {
        boardRows.append(try parseBoardRow(line, lineNumber: lineNumber))
        return
      }
      if line.hasPrefix("+") || line.hasPrefix("９") || raw.hasPrefix("  ９") { return }
      switch line {
      case "先手番", "下手番":
        sideToMove = .sente
        return
      case "後手番", "上手番":
        sideToMove = .gote
        return
      default: break
      }
      guard let colon = line.firstIndex(where: { $0 == "：" || $0 == ":" }) else {
        throw RecordParseError(line: lineNumber, reason: .invalidMoveText(line))
      }
      let key = String(line[..<colon])
      let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
      switch key {
      case "手合割":
        handicap = Handicap.position(named: value)
      case "先手の持駒", "下手の持駒":
        senteHand = try parseHand(value, lineNumber: lineNumber)
      case "後手の持駒", "上手の持駒":
        goteHand = try parseHand(value, lineNumber: lineNumber)
      default:
        metadata.append(RecordMetadataEntry(key: key, value: value))
      }
    }

    func parseBoardRow(_ line: String, lineNumber: Int) throws -> [Piece?] {
      let body = line.dropFirst().prefix { $0 != "|" }
      var cells: [Piece?] = []
      var iterator = body.makeIterator()
      while let marker = iterator.next() {
        guard let name = iterator.next() else {
          throw RecordParseError(line: lineNumber, reason: .invalidBoard)
        }
        if name == "・" {
          cells.append(nil)
          continue
        }
        guard let kind = Notation.boardKind(name),
          marker == "v" || marker == " " || marker == "　" || marker == "^"
        else {
          throw RecordParseError(line: lineNumber, reason: .invalidBoard)
        }
        cells.append(Piece(kind: kind, color: marker == "v" ? .gote : .sente))
      }
      guard cells.count == 9 else {
        throw RecordParseError(line: lineNumber, reason: .invalidBoard)
      }
      return cells
    }

    func parseHand(_ value: String, lineNumber: Int) throws -> Hand {
      var hand = Hand()
      if value == "なし" || value.isEmpty { return hand }
      for token in value.split(whereSeparator: { $0 == "　" || $0 == " " }) {
        guard let kind = Notation.boardKind(token.first!), kind.isHandPiece,
          let count = Notation.parseKanjiNumber(token.dropFirst()),
          (1...18).contains(count), hand.count(of: kind) <= 18 - count
        else {
          throw RecordParseError(line: lineNumber, reason: .invalidHand)
        }
        hand.add(kind, count: count)
      }
      return hand
    }

    /// Builds the record from the header on the first move-section line.
    mutating func start(_ lineNumber: Int) throws {
      if record != nil { return }
      let position: Position
      if !boardRows.isEmpty {
        guard boardRows.count == 9 else {
          throw RecordParseError(line: lineNumber, reason: .invalidBoard)
        }
        var pieces: [Square: Piece] = [:]
        for (rankIndex, row) in boardRows.enumerated() {
          for (column, piece) in row.enumerated() {
            if let piece { pieces[Square(file: 9 - column, rank: rankIndex + 1)] = piece }
          }
        }
        position = Position(
          board: pieces, senteHand: senteHand, goteHand: goteHand,
          sideToMove: sideToMove ?? .sente)
      } else {
        position = handicap ?? .startpos
      }
      record = GameRecord(initialPosition: position)
      record!.metadata = metadata
      lines = [[GameRecord.rootID]]
    }

    mutating func consumeMove(_ line: String, lineNumber: Int) throws {
      try start(lineNumber)
      let record = self.record!
      let numberText = line.prefix { $0.isNumber }
      guard let number = Int(numberText) else {
        throw RecordParseError(line: lineNumber, reason: .invalidMoveText(line))
      }
      if let variationPly = pendingVariationPly {
        pendingVariationPly = nil
        guard number == variationPly,
          let branchLine = lines.last(where: { line in
            line.contains { record[$0].ply == variationPly }
          }),
          let sibling = branchLine.first(where: { record[$0].ply == variationPly }),
          let parent = record[sibling].parent
        else {
          throw RecordParseError(
            line: lineNumber, reason: .missingVariationBranch(ply: variationPly))
        }
        current = parent
        lines.append([])
      }
      let expected = record[current].ply + 1
      guard number == expected else {
        throw RecordParseError(
          line: lineNumber, reason: .unexpectedMoveNumber(expected: expected, found: number))
      }
      var body = line.dropFirst(numberText.count).trimmingCharacters(in: .whitespaces)
      var timeSpent: Int?
      if let open = body.lastIndex(of: "("), body.hasSuffix(")") || body.hasSuffix(")+") {
        let inside = body[body.index(after: open)...].prefix { $0 != ")" }
        if inside.contains("/") {
          guard let spent = parseTime(inside.prefix { $0 != "/" }) else {
            throw RecordParseError(line: lineNumber, reason: .invalidMoveText(body))
          }
          timeSpent = spent
          body = String(body[..<open]).trimmingCharacters(in: .whitespaces)
        }
      }
      if body.hasSuffix("+") { body = String(body.dropLast()).trimmingCharacters(in: .whitespaces) }
      let move = try parseMove(body, record: record, lineNumber: lineNumber)
      do {
        current = try self.record!.append(move, to: current, timeSpent: timeSpent)
      } catch RecordError.moveAfterSpecial {
        throw RecordParseError(line: lineNumber, reason: .moveAfterSpecial)
      } catch RecordError.illegalMove(_, let error) {
        throw RecordParseError(line: lineNumber, reason: .illegalMove(body, error))
      }
      lines[lines.count - 1].append(current)
    }

    func parseTime(_ text: Substring) -> Int? {
      let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":")
      guard parts.count == 2, let minutes = Int(parts[0]), let seconds = Int(parts[1]),
        minutes >= 0, (0..<60).contains(seconds), minutes <= (Int.max - seconds) / 60
      else {
        return nil
      }
      return minutes * 60 + seconds
    }

    func parseMove(_ text: String, record: GameRecord, lineNumber: Int) throws -> RecordMove {
      if let special = Notation.specialNames.first(where: { text.hasPrefix($0.0) }) {
        return .special(special.1)
      }
      let invalid = RecordParseError(line: lineNumber, reason: .invalidMoveText(text))
      var rest = Substring(text)
      let destination: Square
      if rest.hasPrefix("同") {
        guard case .move(let previous) = record[current].move else { throw invalid }
        switch previous {
        case .normal(_, let to, _), .drop(_, let to): destination = to
        }
        rest = rest.dropFirst().drop { $0 == "　" || $0 == " " }
      } else {
        guard rest.count >= 2, let file = Notation.file(rest.first!),
          let rank = Notation.rank(rest.dropFirst().first!)
        else { throw invalid }
        destination = Square(file: file, rank: rank)
        rest = rest.dropFirst(2)
      }
      guard let (name, kind) = Notation.moveNames.first(where: { rest.hasPrefix($0.0) }) else {
        throw invalid
      }
      rest = rest.dropFirst(name.count).drop { $0 == "　" || $0 == " " }
      var promote = false
      var explicitDrop = false
      if rest.hasPrefix("不成") || rest.hasPrefix("生") {
        rest = rest.dropFirst(rest.hasPrefix("生") ? 1 : 2)
      } else if rest.hasPrefix("成") {
        promote = true
        rest = rest.dropFirst()
      } else if rest.hasPrefix("打") {
        explicitDrop = true
        rest = rest.dropFirst()
      }
      if rest.hasPrefix("("), rest.hasSuffix(")"), rest.count == 4,
        let file = rest.dropFirst().first?.wholeNumberValue,
        let rank = rest.dropFirst(2).first?.wholeNumberValue, !explicitDrop,
        (1...9).contains(file), (1...9).contains(rank)
      {
        let from = Square(file: file, rank: rank)
        guard record[current].position.piece(at: from)?.kind == kind else { throw invalid }
        return .move(.normal(from: from, to: destination, promote: promote))
      }
      guard rest.isEmpty, kind.isHandPiece, !promote else { throw invalid }
      return .move(.drop(kind: kind, to: destination))
    }

    mutating func finish() throws -> GameRecord {
      try start(0)
      return record!
    }
  }

  // MARK: - Writing

  /// Writes UTF-8 KIFU text. Variations follow the main line, deepest branch point first,
  /// so a reader that attaches each 変化 to the latest line containing that ply restores the tree.
  public static func write(_ record: GameRecord) -> String {
    var output = "#KIF version=2.0 encoding=UTF-8\n"
    for entry in record.metadata { output += "\(entry.key)：\(entry.value)\n" }
    let initial = record.initialPosition
    if let name = Handicap.name(of: initial) {
      output += "手合割：\(name)\n"
    } else {
      output += boardDiagram(initial)
    }
    output += moveSectionHeader + "\n"
    output += annotations(record[GameRecord.rootID])
    writeLine(from: record.mainline.dropFirst().first, record: record, into: &output)
    return output
  }

  private static func writeLine(
    from start: RecordNode.ID?, record: GameRecord, into output: inout String
  ) {
    guard let start else { return }
    var branchPoints: [RecordNode.ID] = []
    var node: RecordNode.ID? = start
    while let id = node {
      let siblings = record[record[id].parent!].children
      let hasNextSibling = siblings.last != id
      if hasNextSibling { branchPoints.append(id) }
      output += moveLine(id, record: record, marked: hasNextSibling)
      output += annotations(record[id])
      node = record[id].children.first
    }
    for id in branchPoints.reversed() {
      let siblings = record[record[id].parent!].children
      let next = siblings[siblings.firstIndex(of: id)! + 1]
      output += "\n変化：\(record[next].ply)手\n"
      writeLine(from: next, record: record, into: &output)
    }
  }

  private static func annotations(_ node: RecordNode) -> String {
    var output = ""
    if !node.comment.isEmpty {
      for line in node.comment.split(separator: "\n", omittingEmptySubsequences: false) {
        output += "*\(line)\n"
      }
    }
    if !node.bookmark.isEmpty { output += "&\(node.bookmark)\n" }
    return output
  }

  private static func moveLine(_ id: RecordNode.ID, record: GameRecord, marked: Bool) -> String {
    let node = record[id]
    let parent = record[node.parent!]
    var text: String
    switch node.move! {
    case .special(let special):
      text = Notation.specialName(special)
    case .move(let move):
      text = moveText(move, before: parent)
    }
    let marker = marked ? "+" : ""
    guard let spent = node.timeSpent else {
      return "\(pad(node.ply, 4, " ")) \(text)\(marker)\n"
    }
    let width = text.reduce(0) { $0 + ($1.isASCII ? 1 : 2) }
    text += String(repeating: " ", count: max(1, 14 - width))
    let total = record.path(to: id).reduce(0) { total, ancestor in
      guard record[ancestor].ply % 2 == node.ply % 2,
        let elapsed = record[ancestor].timeSpent, elapsed >= 0
      else { return total }
      return total + min(elapsed, Int.max - total)
    }
    let time =
      "(\(pad(spent / 60, 2, " ")):\(pad(spent % 60, 2, "0"))/"
      + "\(pad(total / 3600, 2, "0")):\(pad(total / 60 % 60, 2, "0")):\(pad(total % 60, 2, "0")))"
    return "\(pad(node.ply, 4, " ")) \(text)\(time)\(marker)\n"
  }

  static func moveText(_ move: Move, before parent: RecordNode) -> String {
    switch move {
    case .drop(let kind, let to):
      return square(to) + Notation.moveName(kind) + "打"
    case .normal(let from, let to, let promote):
      var previousTo: Square?
      if case .move(let previous) = parent.move {
        switch previous {
        case .normal(_, let to, _), .drop(_, let to): previousTo = to
        }
      }
      let kind = parent.position.piece(at: from)!.kind
      var text = previousTo == to ? "同　" : square(to)
      text += Notation.moveName(kind)
      if promote {
        text += "成"
      } else if parent.position.promotionOptions(from: from, to: to) == .optional {
        text += "不成"
      }
      return text + "(\(from.file)\(from.rank))"
    }
  }

  /// Returns the Japanese move notation used in KIF, relative to the supplied parent node.
  public static func japaneseMoveText(_ move: Move, before parent: RecordNode) -> String {
    moveText(move, before: parent)
  }

  private static func square(_ square: Square) -> String {
    "\(Notation.fileDigits[square.file - 1])\(Notation.rankKanji[square.rank - 1])"
  }

  private static func pad(_ value: Int, _ width: Int, _ fill: Character) -> String {
    let text = String(value)
    return String(repeating: fill, count: max(0, width - text.count)) + text
  }

  static func boardDiagram(_ position: Position) -> String {
    var output = "後手の持駒：\(handText(position.hand(for: .gote)))\n"
    output += "  ９ ８ ７ ６ ５ ４ ３ ２ １\n+---------------------------+\n"
    for rank in 1...9 {
      output += "|"
      for file in stride(from: 9, through: 1, by: -1) {
        if let piece = position.piece(at: Square(file: file, rank: rank)) {
          output += (piece.color == .gote ? "v" : " ") + String(Notation.boardName(piece.kind))
        } else {
          output += " ・"
        }
      }
      output += "|\(Notation.rankKanji[rank - 1])\n"
    }
    output += "+---------------------------+\n"
    output += "先手の持駒：\(handText(position.hand(for: .sente)))\n"
    if position.sideToMove == .gote { output += "後手番\n" }
    return output
  }

  private static func handText(_ hand: Hand) -> String {
    guard !hand.isEmpty else { return "なし" }
    let order: [PieceKind] = [.rook, .bishop, .gold, .silver, .knight, .lance, .pawn]
    return order.compactMap { kind -> String? in
      let count = hand.count(of: kind)
      guard count > 0 else { return nil }
      return Notation.moveName(kind) + (count > 1 ? Notation.kanjiNumber(count) : "") + "　"
    }.joined()
  }
}
