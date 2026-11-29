import Foundation

public enum RecordFormat: String, Sendable {
  case kif
  case csa
  case usi
}

/// Parse failure with the 1-based line number when known, for inline display.
public struct RecordParseError: Error, Sendable, Equatable {
  public enum Reason: Sendable, Equatable {
    case undecodableText
    case invalidBoard
    case invalidHand
    case invalidMoveText(String)
    case unexpectedMoveNumber(expected: Int, found: Int)
    case illegalMove(String, MoveError)
    case moveAfterSpecial
    case missingVariationBranch(ply: Int)
    case invalidPosition
  }

  public let line: Int?
  public let reason: Reason

  public init(line: Int?, reason: Reason) {
    self.line = line
    self.reason = reason
  }

  public var message: String {
    let detail: String
    switch reason {
    case .undecodableText: detail = "文字コードを判別できません"
    case .invalidBoard: detail = "局面図が不正です"
    case .invalidHand: detail = "持駒の表記が不正です"
    case .invalidMoveText(let text): detail = "指し手を読めません: \(text)"
    case .unexpectedMoveNumber(let expected, let found):
      detail = "手数が合いません（\(expected)手目のはずが\(found)手目）"
    case .illegalMove(let text, let error): detail = "不正な指し手です: \(text)（\(error)）"
    case .moveAfterSpecial: detail = "終局の後に指し手があります"
    case .missingVariationBranch(let ply): detail = "変化の分岐元（\(ply)手目）がありません"
    case .invalidPosition: detail = "局面が不正です"
    }
    guard let line else { return detail }
    return "\(line)行目: \(detail)"
  }
}

public enum RecordText {
  /// Decodes record bytes without relying on the file extension: UTF-8 (with or without BOM)
  /// when valid, otherwise Windows-31J (the Shift_JIS variant written by Japanese shogi software).
  public static func decode(_ data: Data) throws -> String {
    var bytes = data
    if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes = bytes.dropFirst(3) }
    if let text = String(data: bytes, encoding: .utf8) { return text }
    let windows31J = String.Encoding(
      rawValue: CFStringConvertEncodingToNSStringEncoding(
        CFStringEncoding(CFStringEncodings.dosJapanese.rawValue)))
    if let text = String(data: bytes, encoding: windows31J) { return text }
    throw RecordParseError(line: nil, reason: .undecodableText)
  }

  public static func detectFormat(_ text: String) -> RecordFormat {
    for rawLine in text.split(whereSeparator: \.isNewline) {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      if line.isEmpty || line.hasPrefix("'") || line.hasPrefix("#") { continue }
      if line.hasPrefix("position ") || line.hasPrefix("sfen ") { return .usi }
      if line.split(separator: " ").count == 4, (try? Position(sfen: line)) != nil { return .usi }
      if line.hasPrefix("V2") || line.hasPrefix("V3") || line.hasPrefix("PI")
        || line.hasPrefix("P1") || line.hasPrefix("N+") || line.hasPrefix("N-")
        || line.hasPrefix("$")
      {
        return .csa
      }
      return .kif
    }
    return .kif
  }

  /// Reads KIF, KIFU, CSA or USI/SFEN text.
  public static func parse(_ text: String) throws -> GameRecord {
    switch detectFormat(text) {
    case .kif: return try KIFFormat.parse(text)
    case .csa: return try CSAFormat.parse(text)
    case .usi:
      do {
        return try GameRecord(usiPosition: text.trimmingCharacters(in: .whitespacesAndNewlines))
      } catch {
        throw RecordParseError(line: 1, reason: .invalidPosition)
      }
    }
  }

  public static func parse(_ data: Data) throws -> GameRecord {
    try parse(decode(data))
  }

  static func lines(_ text: String) -> [Substring] {
    var text = Substring(text)
    if text.first == "\u{FEFF}" { text = text.dropFirst() }
    return text.split(
      omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }
    )
  }
}

/// Standard starting positions keyed by their KIF 手合割 name.
enum Handicap {
  static let table: [(name: String, sfen: String)] = [
    ("平手", "lnsgkgsnl/1r5b1/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL b - 1"),
    ("香落ち", "lnsgkgsn1/1r5b1/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL w - 1"),
    ("右香落ち", "1nsgkgsnl/1r5b1/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL w - 1"),
    ("角落ち", "lnsgkgsnl/1r7/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL w - 1"),
    ("飛車落ち", "lnsgkgsnl/7b1/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL w - 1"),
    ("飛香落ち", "lnsgkgsn1/7b1/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL w - 1"),
    ("二枚落ち", "lnsgkgsnl/9/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL w - 1"),
    ("四枚落ち", "1nsgkgsn1/9/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL w - 1"),
    ("六枚落ち", "2sgkgs2/9/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL w - 1"),
    ("八枚落ち", "3gkg3/9/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL w - 1"),
    ("十枚落ち", "4k4/9/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL w - 1"),
  ]

  static func position(named name: String) -> Position? {
    guard let sfen = table.first(where: { $0.name == name })?.sfen else { return nil }
    return try? Position(sfen: sfen)
  }

  static func name(of position: Position) -> String? {
    let sfen = position.sfen
    return table.first { $0.sfen == sfen }?.name
  }
}

/// Japanese notation shared by KIF reading and writing.
enum Notation {
  static let fileDigits: [Character] = ["１", "２", "３", "４", "５", "６", "７", "８", "９"]
  static let rankKanji: [Character] = ["一", "二", "三", "四", "五", "六", "七", "八", "九"]

  static func file(_ character: Character) -> Int? {
    if let index = fileDigits.firstIndex(of: character) { return index + 1 }
    if let value = character.wholeNumberValue, (1...9).contains(value) { return value }
    return nil
  }

  static func rank(_ character: Character) -> Int? {
    if let index = rankKanji.firstIndex(of: character) { return index + 1 }
    if let value = character.wholeNumberValue, (1...9).contains(value) { return value }
    return nil
  }

  static func moveName(_ kind: PieceKind) -> String {
    switch kind {
    case .pawn: "歩"
    case .lance: "香"
    case .knight: "桂"
    case .silver: "銀"
    case .gold: "金"
    case .bishop: "角"
    case .rook: "飛"
    case .king: "玉"
    case .promotedPawn: "と"
    case .promotedLance: "成香"
    case .promotedKnight: "成桂"
    case .promotedSilver: "成銀"
    case .horse: "馬"
    case .dragon: "龍"
    }
  }

  static func boardName(_ kind: PieceKind) -> Character {
    switch kind {
    case .promotedLance: "杏"
    case .promotedKnight: "圭"
    case .promotedSilver: "全"
    default: moveName(kind).first!
    }
  }

  /// Longest names first so 成香 is not read as 成 + 香.
  static let moveNames: [(String, PieceKind)] = [
    ("成香", .promotedLance), ("成桂", .promotedKnight), ("成銀", .promotedSilver),
    ("歩", .pawn), ("香", .lance), ("桂", .knight), ("銀", .silver), ("金", .gold),
    ("角", .bishop), ("飛", .rook), ("玉", .king), ("王", .king), ("と", .promotedPawn),
    ("杏", .promotedLance), ("圭", .promotedKnight), ("全", .promotedSilver), ("馬", .horse),
    ("龍", .dragon), ("竜", .dragon),
  ]

  static func boardKind(_ character: Character) -> PieceKind? {
    moveNames.first { $0.0 == String(character) }?.1
  }

  static let numberKanji: [Character] = ["一", "二", "三", "四", "五", "六", "七", "八", "九"]

  static func kanjiNumber(_ value: Int) -> String {
    precondition((1...18).contains(value))
    if value < 10 { return String(numberKanji[value - 1]) }
    return value == 10 ? "十" : "十" + String(numberKanji[value - 11])
  }

  static func parseKanjiNumber(_ text: Substring) -> Int? {
    if text.isEmpty { return 1 }
    if let value = Int(text) { return value }
    var total = 0
    var rest = text
    if rest.first == "十" {
      total = 10
      rest = rest.dropFirst()
    }
    if rest.isEmpty { return total }
    guard rest.count == 1, let index = numberKanji.firstIndex(of: rest.first!) else { return nil }
    return total + index + 1
  }

  static let specialNames: [(String, RecordSpecial)] = [
    ("投了", .resign), ("中断", .interrupt), ("千日手", .repetitionDraw), ("持将棋", .impasse),
    ("切れ負け", .timeUp), ("反則勝ち", .illegalWin), ("反則負け", .illegalLoss),
    ("入玉勝ち", .enteringKingWin), ("詰み", .mate), ("不詰", .noMate), ("引き分け", .draw),
    ("封じ手", .sealedMove),
  ]

  static func specialName(_ special: RecordSpecial) -> String {
    specialNames.first { $0.1 == special }!.0
  }
}
