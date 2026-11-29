/// How a line of play ends. Stored as a leaf node of the move tree.
public enum RecordSpecial: String, CaseIterable, Hashable, Sendable {
  case resign
  case interrupt
  case repetitionDraw
  case impasse
  case timeUp
  case illegalWin
  case illegalLoss
  case enteringKingWin
  case mate
  case noMate
  case draw
  case sealedMove
}

public enum RecordMove: Hashable, Sendable {
  case move(Move)
  case special(RecordSpecial)
}

/// One node of the move tree. The root (id 0) holds the initial position and no move.
/// Node ids are unique per record, so two branches with the same ply are distinct.
public struct RecordNode: Identifiable, Sendable {
  public typealias ID = Int

  public let id: ID
  public let parent: ID?
  /// The first child continues the line; later children are variations.
  public internal(set) var children: [ID] = []
  /// Moves from the initial position; 0 for the root.
  public let ply: Int
  public let move: RecordMove?
  /// Position after `move`. For a special move it equals the parent position.
  public let position: Position
  public var comment = ""
  public var bookmark = ""
  /// Seconds spent on this move, if recorded.
  public var timeSpent: Int?
  var timeFractionMilliseconds = 0
}

public struct RecordMetadataEntry: Hashable, Sendable {
  public var key: String
  public var value: String

  public init(key: String, value: String) {
    self.key = key
    self.value = value
  }
}

/// A game record: metadata, initial position and a move tree with variations.
public struct GameRecord: Sendable {
  public static let rootID: RecordNode.ID = 0

  public var metadata: [RecordMetadataEntry] = []
  public private(set) var nodes: [RecordNode]

  public init(initialPosition: Position = .startpos) {
    nodes = [RecordNode(id: Self.rootID, parent: nil, ply: 0, move: nil, position: initialPosition)]
  }

  public var initialPosition: Position { nodes[Self.rootID].position }

  public subscript(id: RecordNode.ID) -> RecordNode { nodes[id] }

  public mutating func setComment(_ comment: String, at id: RecordNode.ID) {
    nodes[id].comment = comment
  }

  public mutating func setBookmark(_ bookmark: String, at id: RecordNode.ID) {
    nodes[id].bookmark = bookmark
  }

  mutating func setTimeSpent(_ seconds: Int, milliseconds: Int, at id: RecordNode.ID) {
    nodes[id].timeSpent = seconds
    nodes[id].timeFractionMilliseconds = milliseconds
  }

  public func metadataValue(_ key: String) -> String? {
    metadata.first { $0.key == key }?.value
  }

  /// Appends `move` under `parent`, or returns the existing child with the same move.
  /// Illegal moves and moves after a special move throw and leave the record unchanged.
  @discardableResult
  public mutating func append(
    _ move: RecordMove, to parent: RecordNode.ID, timeSpent: Int? = nil
  ) throws -> RecordNode.ID {
    let parentNode = nodes[parent]
    if case .special = parentNode.move { throw RecordError.moveAfterSpecial }
    if let existing = parentNode.children.first(where: { nodes[$0].move == move }) {
      return existing
    }
    let position: Position
    switch move {
    case .move(let move):
      do {
        position = try parentNode.position.applying(move)
      } catch let error as MoveError {
        throw RecordError.illegalMove(move, error)
      }
    case .special:
      position = parentNode.position
    }
    let id = nodes.count
    nodes.append(
      RecordNode(
        id: id, parent: parent, ply: parentNode.ply + 1, move: move, position: position,
        timeSpent: timeSpent))
    nodes[parent].children.append(id)
    return id
  }

  /// Node ids from the root to `id`, inclusive.
  public func path(to id: RecordNode.ID) -> [RecordNode.ID] {
    var result: [RecordNode.ID] = []
    var current: RecordNode.ID? = id
    while let node = current {
      result.append(node)
      current = nodes[node].parent
    }
    return result.reversed()
  }

  /// The line through `id`: its path from the root, then first children to the end.
  public func line(through id: RecordNode.ID) -> [RecordNode.ID] {
    var result = path(to: id)
    var current = id
    while let next = nodes[current].children.first {
      result.append(next)
      current = next
    }
    return result
  }

  public var mainline: [RecordNode.ID] { line(through: Self.rootID) }

  public var hasVariations: Bool { nodes.contains { $0.children.count > 1 } }

  /// True when CSA output would drop variations, comments or bookmarks.
  public var csaDropsContent: Bool {
    hasVariations || nodes.contains { !$0.comment.isEmpty || !$0.bookmark.isEmpty }
  }

  /// USI `position` command for the position after `id`, including the move history.
  public func usiPosition(at id: RecordNode.ID) -> String {
    let moves = path(to: id).compactMap { node -> String? in
      if case .move(let move) = nodes[node].move { return move.usi }
      return nil
    }
    var command =
      initialPosition.sfen == Position.startpos.sfen
      ? "position startpos" : "position sfen \(initialPosition.sfen)"
    if !moves.isEmpty { command += " moves " + moves.joined(separator: " ") }
    return command
  }

  /// Parses `position startpos|sfen ... [moves ...]`, `sfen ...` or a bare SFEN.
  public init(usiPosition text: String) throws {
    var tokens = text.split(whereSeparator: \.isWhitespace).map(String.init)
    if tokens.first == "position" { tokens.removeFirst() }
    let position: Position
    if tokens.first == "startpos" {
      tokens.removeFirst()
      position = .startpos
    } else {
      if tokens.first == "sfen" { tokens.removeFirst() }
      guard tokens.count >= 4 else { throw RecordError.invalidPosition }
      do {
        position = try Position(sfen: tokens[0..<4].joined(separator: " "))
      } catch {
        throw RecordError.invalidPosition
      }
      tokens.removeFirst(4)
    }
    self.init(initialPosition: position)
    guard !tokens.isEmpty else { return }
    guard tokens.removeFirst() == "moves" else { throw RecordError.invalidPosition }
    var parent = Self.rootID
    for token in tokens {
      guard let move = try? Move(usi: token) else { throw RecordError.invalidMoveText(token) }
      parent = try append(.move(move), to: parent)
    }
  }
}

public enum RecordError: Error, Sendable, Equatable {
  case moveAfterSpecial
  case illegalMove(Move, MoveError)
  case invalidPosition
  case invalidMoveText(String)
}
