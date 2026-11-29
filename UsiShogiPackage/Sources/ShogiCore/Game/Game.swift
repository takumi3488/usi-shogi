public enum PlayerKind: Sendable, Equatable {
  case human
  case engine
}

/// Why a game stopped without a winner. Interrupted games are saved but never scored.
public enum InterruptReason: Sendable, Equatable {
  case userAbort
  case disconnected
  case engineCrashed
  /// The engine sent an illegal move or declaration; the board was not changed.
  case engineProtocolError
}

public enum GameResult: Sendable, Equatable {
  case resignation(loser: Color)
  case checkmate(winner: Color)
  case declaration(winner: Color)
  case repetitionDraw
  case perpetualCheck(loser: Color)
  case timeout(loser: Color)
  case interrupted(InterruptReason)

  public var winner: Color? {
    switch self {
    case .resignation(let loser), .perpetualCheck(let loser), .timeout(let loser): loser.opponent
    case .checkmate(let winner), .declaration(let winner): winner
    case .repetitionDraw, .interrupted: nil
    }
  }

  /// `gameover` for an engine playing `color`; nil when the game was interrupted (no result).
  public func usiGameover(for color: Color) -> String? {
    switch self {
    case .interrupted: nil
    case .repetitionDraw: "draw"
    default: winner == color ? "win" : "lose"
    }
  }

  var recordSpecial: RecordSpecial {
    switch self {
    case .resignation: .resign
    case .checkmate: .mate
    case .declaration: .enteringKingWin
    case .repetitionDraw: .repetitionDraw
    case .perpetualCheck: .illegalWin
    case .timeout: .timeUp
    case .interrupted: .interrupt
    }
  }
}

public enum MoveSubmission: Sendable, Equatable {
  case accepted(RecordNode.ID)
  /// Illegal human input; nothing changed and the clock keeps running.
  case rejected(MoveError)
  case notYourTurn
  /// The move arrived at or after the deadline; the mover lost on time.
  case timedOut
  /// The game had already ended; the move is ignored.
  case ignoredAfterEnd
}

/// One game: players, clock, record and result. Callers pass monotonic instants so
/// late arrivals (network, promotion choice) count against the mover.
public struct Game: Sendable {
  public typealias Instant = GameClock.Instant

  public let sente: PlayerKind
  public let gote: PlayerKind
  public private(set) var record: GameRecord
  public private(set) var current: RecordNode.ID
  public private(set) var clock: GameClock
  public private(set) var result: GameResult?
  private var history: PositionHistory

  public init(
    sente: PlayerKind, gote: PlayerKind, timeControl: TimeControl,
    initialPosition: Position = .startpos
  ) {
    self.sente = sente
    self.gote = gote
    record = GameRecord(initialPosition: initialPosition)
    current = GameRecord.rootID
    clock = GameClock(control: timeControl)
    history = PositionHistory(startingAt: initialPosition)
  }

  public var position: Position { record[current].position }
  public var sideToMove: Color { position.sideToMove }
  public func player(_ color: Color) -> PlayerKind { color == .sente ? sente : gote }

  /// Starts the clock. For engine games call this once the engine is ready.
  public mutating func start(at instant: Instant) {
    guard result == nil, clock.running == nil else { return }
    clock.start(sideToMove, at: instant)
  }

  public mutating func submit(_ move: Move, by color: Color, at instant: Instant) -> MoveSubmission
  {
    guard result == nil else { return .ignoredAfterEnd }
    guard color == sideToMove, clock.running != nil else { return .notYourTurn }
    if clock.isExpired(at: instant) {
      end(.timeout(loser: color), at: instant)
      return .timedOut
    }
    if case .failure(let error) = position.validate(move) {
      if player(color) == .engine { end(.interrupted(.engineProtocolError), at: instant) }
      return .rejected(error)
    }
    let elapsed = clock.stop(at: instant)
    // Validated above, so neither apply nor append can fail.
    let node = try! record.append(.move(move), to: current, timeSpent: Int(elapsed / 1000))
    current = node
    let next = position
    if next.isCheckmate {
      end(.checkmate(winner: color), at: instant)
    } else {
      switch history.append(next) {
      case .draw: end(.repetitionDraw, at: instant)
      case .perpetualCheckLoser(let loser): end(.perpetualCheck(loser: loser), at: instant)
      case nil: clock.start(next.sideToMove, at: instant)
      }
    }
    return .accepted(node)
  }

  public mutating func resign(_ color: Color, at instant: Instant) -> Bool {
    guard result == nil, color == sideToMove else { return false }
    if clock.isExpired(at: instant) {
      end(.timeout(loser: color), at: instant)
      return false
    }
    end(.resignation(loser: color), at: instant)
    return true
  }

  /// 入玉宣言 by the side to move. An invalid human declaration changes nothing;
  /// an invalid engine declaration interrupts the game as a protocol error.
  public mutating func declareWin(_ color: Color, at instant: Instant) -> Bool {
    guard result == nil, color == sideToMove else { return false }
    if clock.isExpired(at: instant) {
      end(.timeout(loser: color), at: instant)
      return false
    }
    guard position.canDeclareWin(for: color) else {
      if player(color) == .engine { end(.interrupted(.engineProtocolError), at: instant) }
      return false
    }
    end(.declaration(winner: color), at: instant)
    return true
  }

  /// Ends the game on time if the running side has passed its deadline.
  public mutating func checkTimeout(at instant: Instant) {
    guard result == nil, let running = clock.running, clock.isExpired(at: instant) else { return }
    end(.timeout(loser: running.color), at: instant)
  }

  public mutating func interrupt(_ reason: InterruptReason, at instant: Instant) {
    guard result == nil else { return }
    end(.interrupted(reason), at: instant)
  }

  private mutating func end(_ result: GameResult, at instant: Instant) {
    let elapsed = clock.stop(at: instant)
    self.result = result
    let timeSpent: Int? =
      switch result {
      case .resignation, .timeout, .declaration, .interrupted: Int(elapsed / 1000)
      default: nil
      }
    current = try! record.append(.special(result.recordSpecial), to: current, timeSpent: timeSpent)
  }
}
