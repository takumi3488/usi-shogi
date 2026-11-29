/// Engine access shared by the Mac local engine and the home JSON API (usi-json-api
/// `docs/api.md`). Searches are identified by a client-chosen `searchID`; every started search
/// ends with exactly one terminal event (`bestMove` or `searchFailed`) carrying that id.
public protocol EngineClient: Sendable {
  var events: AsyncStream<EngineClientEvent> { get }

  /// `usi` … `usiok`, then `isready` … `readyok`. Emits `.ready`.
  func prepare() async
  /// Applies option values (`setoption` + `isready`). Only when no search is outstanding.
  func setOptions(_ values: [String: String]) async
  /// `usinewgame` after confirming readiness. Emits `.gameStarted`.
  func newGame() async
  func go(_ search: EngineSearch) async
  func stop(searchID: String) async
  func ponderHit(searchID: String) async
  /// Result from the engine's point of view; never sent for interrupted games.
  func gameover(_ result: USIGameover) async
  func quit() async
}

public enum EngineSearchMode: String, Sendable, Equatable {
  case normal
  case ponder
  case analysis
}

public struct EngineSearch: Sendable, Equatable {
  /// 1–64 characters of `[A-Za-z0-9_-]`, unique per connection.
  public let searchID: String
  public let position: USIPositionBase
  /// Every move from `position`; for `.ponder` the last one is the predicted opponent move.
  public let moves: [String]
  public let mode: EngineSearchMode
  /// Required for `.normal` and `.ponder`.
  public let clock: USIClockSnapshot?

  public init(
    searchID: String, position: USIPositionBase, moves: [String], mode: EngineSearchMode,
    clock: USIClockSnapshot?
  ) {
    self.searchID = searchID
    self.position = position
    self.moves = moves
    self.mode = mode
    self.clock = clock
  }
}

public enum EngineClientEvent: Sendable, Equatable {
  case ready(name: String, author: String, options: [USIOption])
  case gameStarted
  /// Raw engine values: scores are from the side to move at the searched position.
  case info(searchID: String, USIInfo)
  case bestMove(searchID: String, USIBestMove, ponder: String?, stopped: Bool)
  case searchFailed(searchID: String, message: String)
  /// A request was refused; the connection stays usable.
  case requestError(code: String, message: String)
  /// The connection or engine is gone; a new client is needed to continue.
  case closed(reason: String)
}

/// One analysis candidate (MultiPV line) for display. `score` is already from sente's view.
public struct AnalysisCandidate: Sendable, Equatable, Identifiable {
  public var id: Int { multipv }
  public let multipv: Int
  public let score: USIScore?
  public let depth: Int?
  public let nodes: Int64?
  /// Principal variation in USI notation, starting from the analyzed position.
  public let pv: [String]

  public init(multipv: Int, score: USIScore?, depth: Int?, nodes: Int64?, pv: [String]) {
    self.multipv = multipv
    self.score = score
    self.depth = depth
    self.nodes = nodes
    self.pv = pv
  }
}
