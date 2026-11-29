public struct PositionKey: Hashable, Sendable {
  public let sfen: String

  init(sfen: String) {
    self.sfen = sfen
  }
}

public enum RepetitionResult: Sendable, Equatable {
  case draw
  case perpetualCheckLoser(Color)
}

public struct PositionHistory: Sendable {
  private struct Entry: Sendable {
    let key: PositionKey
    let mover: Color?
    let gaveCheck: Bool
  }

  private var entries: [Entry] = []
  public private(set) var result: RepetitionResult?

  public init() {}

  public init(startingAt position: Position) {
    entries = [Entry(key: position.repetitionKey, mover: nil, gaveCheck: false)]
  }

  @discardableResult
  public mutating func append(_ position: Position) -> RepetitionResult? {
    let key = position.repetitionKey
    let mover = entries.isEmpty ? nil : position.sideToMove.opponent
    entries.append(
      Entry(key: key, mover: mover, gaveCheck: mover != nil && position.isInCheck)
    )
    guard result == nil else { return result }

    var firstOccurrence: Int?
    var fourthOccurrence: Int?
    var occurrenceCount = 0
    for index in entries.indices where entries[index].key == key {
      if occurrenceCount == 0 { firstOccurrence = index }
      occurrenceCount += 1
      if occurrenceCount == 4 {
        fourthOccurrence = index
        break
      }
    }
    guard let firstOccurrence, let fourthOccurrence else { return nil }
    result = repetitionResult(from: firstOccurrence, through: fourthOccurrence)
    return result
  }

  private func repetitionResult(from start: Int, through end: Int) -> RepetitionResult {
    var continuousChecker: Color?
    for color in Color.allCases {
      var moves = 0
      var checkedEveryMove = true
      for entry in entries[(start + 1)...end] where entry.mover == color {
        moves += 1
        if !entry.gaveCheck { checkedEveryMove = false }
      }
      if moves > 0 && checkedEveryMove {
        if continuousChecker != nil { return .draw }
        continuousChecker = color
      }
    }
    if let continuousChecker { return .perpetualCheckLoser(continuousChecker) }
    return .draw
  }
}
