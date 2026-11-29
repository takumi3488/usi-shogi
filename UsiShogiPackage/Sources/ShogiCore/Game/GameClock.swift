/// Main time plus byoyomi, in milliseconds as sent to USI engines.
public struct TimeControl: Sendable, Equatable {
  public var mainMilliseconds: Int64
  public var byoyomiMilliseconds: Int64

  public init(mainMilliseconds: Int64, byoyomiMilliseconds: Int64) {
    precondition(mainMilliseconds >= 0 && byoyomiMilliseconds >= 0)
    precondition(mainMilliseconds + byoyomiMilliseconds > 0)
    self.mainMilliseconds = mainMilliseconds
    self.byoyomiMilliseconds = byoyomiMilliseconds
  }
}

/// Monotonic game clock: only the side to move runs. Main time is consumed first, then byoyomi;
/// byoyomi resets every move. A move is in time only if it arrives strictly before the deadline.
public struct GameClock: Sendable {
  public typealias Instant = ContinuousClock.Instant

  public let control: TimeControl
  public private(set) var senteMainMilliseconds: Int64
  public private(set) var goteMainMilliseconds: Int64
  public private(set) var running: (color: Color, since: Instant)?

  public init(control: TimeControl) {
    self.control = control
    senteMainMilliseconds = control.mainMilliseconds
    goteMainMilliseconds = control.mainMilliseconds
  }

  public func mainMilliseconds(for color: Color) -> Int64 {
    color == .sente ? senteMainMilliseconds : goteMainMilliseconds
  }

  public mutating func start(_ color: Color, at instant: Instant) {
    running = (color, instant)
  }

  /// The first instant at which the running side has lost on time.
  public var deadline: Instant? {
    guard let running else { return nil }
    return running.since
      + .milliseconds(mainMilliseconds(for: running.color) + control.byoyomiMilliseconds)
  }

  public func isExpired(at instant: Instant) -> Bool {
    guard let deadline else { return false }
    return instant >= deadline
  }

  /// Stops the running side at `instant` and returns the milliseconds it used.
  @discardableResult
  public mutating func stop(at instant: Instant) -> Int64 {
    guard let running else { return 0 }
    let elapsed = max(0, Self.milliseconds(instant - running.since))
    let main = mainMilliseconds(for: running.color)
    let remaining = max(0, main - elapsed)
    if running.color == .sente {
      senteMainMilliseconds = remaining
    } else {
      goteMainMilliseconds = remaining
    }
    self.running = nil
    return elapsed
  }

  /// Remaining main time at `instant` for both sides, as `go btime wtime byoyomi` expects.
  public func remainingMain(at instant: Instant) -> (sente: Int64, gote: Int64) {
    var sente = senteMainMilliseconds
    var gote = goteMainMilliseconds
    if let running {
      let elapsed = max(0, Self.milliseconds(instant - running.since))
      if running.color == .sente {
        sente = max(0, sente - elapsed)
      } else {
        gote = max(0, gote - elapsed)
      }
    }
    return (sente, gote)
  }

  static func milliseconds(_ duration: Duration) -> Int64 {
    let (seconds, attoseconds) = duration.components
    return seconds * 1000 + attoseconds / 1_000_000_000_000_000
  }
}
