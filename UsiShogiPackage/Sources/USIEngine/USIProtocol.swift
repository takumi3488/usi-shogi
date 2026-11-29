import Foundation

public enum USISide: Sendable, Equatable {
  case sente
  case gote
}

public enum USIOptionType: String, Sendable, Hashable, Codable, CaseIterable {
  case check
  case spin
  case combo
  case button
  case string
  case filename
}

public struct USIOption: Sendable, Hashable, Codable, Identifiable {
  public var id: String { name }
  public let name: String
  public let type: USIOptionType
  public let defaultValue: String?
  public let minimum: Int?
  public let maximum: Int?
  public let variables: [String]

  public init(
    name: String,
    type: USIOptionType,
    defaultValue: String? = nil,
    minimum: Int? = nil,
    maximum: Int? = nil,
    variables: [String] = []
  ) {
    self.name = name
    self.type = type
    self.defaultValue = defaultValue
    self.minimum = minimum
    self.maximum = maximum
    self.variables = variables
  }
}

public enum USIScoreBound: Sendable, Equatable {
  case none
  case lower
  case upper
}

public enum USIScore: Sendable, Equatable {
  case centipawns(Int, bound: USIScoreBound)
  case mate(Int, bound: USIScoreBound)

  public func sentePerspective(sideToMove: USISide) -> USIScore {
    guard sideToMove == .gote else { return self }
    switch self {
    case .centipawns(let value, let bound):
      return .centipawns(-value, bound: bound.flipped)
    case .mate(let value, let bound):
      return .mate(-value, bound: bound.flipped)
    }
  }
}

extension USIScoreBound {
  fileprivate var flipped: USIScoreBound {
    switch self {
    case .none: .none
    case .lower: .upper
    case .upper: .lower
    }
  }
}

public struct USIInfo: Sendable, Equatable {
  public let depth: Int?
  public let selectiveDepth: Int?
  public let multiPV: Int?
  public let score: USIScore?
  public let nodes: Int64?
  public let nodesPerSecond: Int64?
  public let timeMilliseconds: Int64?
  public let hashFull: Int?
  public let principalVariation: [String]?

  public init(
    depth: Int? = nil,
    selectiveDepth: Int? = nil,
    multiPV: Int? = nil,
    score: USIScore? = nil,
    nodes: Int64? = nil,
    nodesPerSecond: Int64? = nil,
    timeMilliseconds: Int64? = nil,
    hashFull: Int? = nil,
    principalVariation: [String]? = nil
  ) {
    self.depth = depth
    self.selectiveDepth = selectiveDepth
    self.multiPV = multiPV
    self.score = score
    self.nodes = nodes
    self.nodesPerSecond = nodesPerSecond
    self.timeMilliseconds = timeMilliseconds
    self.hashFull = hashFull
    self.principalVariation = principalVariation
  }
}

public enum USIBestMove: Sendable, Equatable {
  case move(String)
  case resign
  case win
}

public enum USIEngineMessage: Sendable, Equatable {
  case idName(String)
  case idAuthor(String)
  case option(USIOption)
  case usiOK
  case readyOK
  case info(USIInfo)
  case string(String)
  case bestMove(USIBestMove, ponder: String?)
}

public enum USIProtocol {
  public static func parse(_ line: String) -> USIEngineMessage? {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if trimmed == "usiok" { return .usiOK }
    if trimmed == "readyok" { return .readyOK }
    if trimmed.hasPrefix("id name ") { return .idName(String(trimmed.dropFirst(8))) }
    if trimmed.hasPrefix("id author ") { return .idAuthor(String(trimmed.dropFirst(10))) }
    if trimmed.hasPrefix("option ") { return parseOption(trimmed).map(USIEngineMessage.option) }
    if trimmed == "info string" { return .string("") }
    if trimmed.hasPrefix("info string ") {
      return .string(String(trimmed.dropFirst("info string ".count)))
    }
    if trimmed.hasPrefix("info ") { return parseInfo(trimmed).map(USIEngineMessage.info) }
    if trimmed.hasPrefix("string ") { return .string(String(trimmed.dropFirst(7))) }
    if trimmed.hasPrefix("bestmove ") { return parseBestMove(trimmed) }
    return nil
  }

  private static func parseOption(_ line: String) -> USIOption? {
    guard let typeRange = line.range(of: " type ") else { return nil }
    let prefix = String(line[..<typeRange.lowerBound])
    guard prefix.hasPrefix("option name ") else { return nil }
    let name = String(prefix.dropFirst("option name ".count))
    let suffix = line[typeRange.upperBound...]
    let typeEnd = suffix.firstIndex(of: " ") ?? suffix.endIndex
    guard let type = USIOptionType(rawValue: String(suffix[..<typeEnd])), !name.isEmpty else {
      return nil
    }

    let tokens = suffix[typeEnd...].split(whereSeparator: \.isWhitespace).map(String.init)
    let markers: Set<String> = ["default", "min", "max", "var"]
    var defaultValue: String?
    var minimum: Int?
    var maximum: Int?
    var variables: [String] = []
    var index = 0
    while index < tokens.count {
      let marker = tokens[index]
      index += 1
      let start = index
      while index < tokens.count, !markers.contains(tokens[index]) { index += 1 }
      let value = tokens[start..<index].joined(separator: " ")
      switch marker {
      case "default": defaultValue = value.isEmpty ? nil : value
      case "min": minimum = Int(value)
      case "max": maximum = Int(value)
      case "var": if !value.isEmpty { variables.append(value) }
      default: break
      }
    }
    return USIOption(
      name: name,
      type: type,
      defaultValue: defaultValue,
      minimum: minimum,
      maximum: maximum,
      variables: variables
    )
  }

  private static func parseInfo(_ line: String) -> USIInfo? {
    let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
    guard tokens.first == "info" else { return nil }
    var depth: Int?
    var selectiveDepth: Int?
    var multiPV: Int?
    var score: USIScore?
    var nodes: Int64?
    var nps: Int64?
    var time: Int64?
    var hashFull: Int?
    var pv: [String]?
    var index = 1
    while index < tokens.count {
      let token = tokens[index]
      index += 1
      switch token {
      case "depth": depth = consumeInt(tokens, at: &index)
      case "seldepth": selectiveDepth = consumeInt(tokens, at: &index)
      case "multipv": multiPV = consumeInt(tokens, at: &index)
      case "nodes": nodes = consumeInt64(tokens, at: &index)
      case "nps": nps = consumeInt64(tokens, at: &index)
      case "time": time = consumeInt64(tokens, at: &index)
      case "hashfull": hashFull = consumeInt(tokens, at: &index)
      case "score":
        if index + 1 < tokens.count {
          let kind = tokens[index]
          let value = Int(tokens[index + 1])
          index += 2
          var bound: USIScoreBound = .none
          if index < tokens.count, tokens[index] == "lowerbound" {
            bound = .lower
            index += 1
          } else if index < tokens.count, tokens[index] == "upperbound" {
            bound = .upper
            index += 1
          }
          if let value {
            if kind == "cp" { score = .centipawns(value, bound: bound) }
            if kind == "mate" { score = .mate(value, bound: bound) }
          }
        }
      case "pv":
        pv = Array(tokens[index...])
        index = tokens.count
      default: break
      }
    }
    return USIInfo(
      depth: depth,
      selectiveDepth: selectiveDepth,
      multiPV: multiPV,
      score: score,
      nodes: nodes,
      nodesPerSecond: nps,
      timeMilliseconds: time,
      hashFull: hashFull,
      principalVariation: pv
    )
  }

  private static func parseBestMove(_ line: String) -> USIEngineMessage? {
    let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
    guard tokens.count >= 2 else { return nil }
    let bestMove: USIBestMove
    switch tokens[1] {
    case "resign": bestMove = .resign
    case "win": bestMove = .win
    default: bestMove = .move(tokens[1])
    }
    var ponder: String?
    if tokens.count >= 4, tokens[2] == "ponder" { ponder = tokens[3] }
    return .bestMove(bestMove, ponder: ponder)
  }

  private static func consumeInt(_ tokens: [String], at index: inout Int) -> Int? {
    guard index < tokens.count else { return nil }
    defer { index += 1 }
    return Int(tokens[index])
  }

  private static func consumeInt64(_ tokens: [String], at index: inout Int) -> Int64? {
    guard index < tokens.count else { return nil }
    defer { index += 1 }
    return Int64(tokens[index])
  }
}

public enum USIPositionBase: Sendable, Equatable {
  case startPosition
  case sfen(String)
}

public struct USIPosition: Sendable, Equatable {
  public let base: USIPositionBase
  public let moves: [String]

  public init(base: USIPositionBase, moves: [String] = []) {
    self.base = base
    self.moves = moves
  }

  public var command: String {
    let initial: String
    switch base {
    case .startPosition: initial = "position startpos"
    case .sfen(let value): initial = "position sfen \(value)"
    }
    return moves.isEmpty ? initial : "\(initial) moves \(moves.joined(separator: " "))"
  }
}

public enum USIGameover: String, Sendable {
  case win
  case lose
  case draw
}

public enum USICommand: Sendable, Equatable {
  case usi
  case setOption(name: String, value: String?)
  case isReady
  case newGame
  case position(USIPosition)
  case go(btime: Int64, wtime: Int64, byoyomi: Int64)
  case goPonder
  case goInfinite
  case stop
  case ponderHit
  case gameover(USIGameover)
  case quit

  public var line: String {
    switch self {
    case .usi: "usi"
    case .setOption(let name, let value):
      if let value { "setoption name \(name) value \(value)" } else { "setoption name \(name)" }
    case .isReady: "isready"
    case .newGame: "usinewgame"
    case .position(let position): position.command
    case .go(let btime, let wtime, let byoyomi):
      "go btime \(btime) wtime \(wtime) byoyomi \(byoyomi)"
    case .goPonder: "go ponder"
    case .goInfinite: "go infinite"
    case .stop: "stop"
    case .ponderHit: "ponderhit"
    case .gameover(let result): "gameover \(result.rawValue)"
    case .quit: "quit"
    }
  }
}
