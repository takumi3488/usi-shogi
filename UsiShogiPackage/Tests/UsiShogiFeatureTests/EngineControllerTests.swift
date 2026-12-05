import Foundation
import ShogiCore
import Testing
import USIEngine

@testable import UsiShogiFeature

@Test @MainActor func analysisDropsStaleEventsAndConvertsOrderedMultiPV() async throws {
  let client = ScriptedEngineClient(
    prepareResponse: .ready(name: "Engine", author: "", options: []))
  let controller = AnalysisController(client: client)
  var record = GameRecord()
  let node = try record.append(.move(Move(usi: "7g7f")), to: GameRecord.rootID)

  await controller.analyze(record: record, node: GameRecord.rootID)
  let staleID = try #require(await client.calls().searches.first?.searchID)
  await controller.analyze(record: record, node: node)
  let searchID = try #require(await client.calls().searches.last?.searchID)

  await client.send(
    .info(
      searchID: staleID,
      USIInfo(multiPV: 1, score: .centipawns(900, bound: .none), principalVariation: ["7g7f"])))
  await client.send(.bestMove(searchID: staleID, .move("7g7f"), ponder: nil, stopped: true))
  await client.send(
    .info(
      searchID: searchID,
      USIInfo(multiPV: 2, score: .centipawns(30, bound: .lower), principalVariation: ["8c8d"])))
  await client.send(
    .info(
      searchID: searchID,
      USIInfo(multiPV: 1, score: .centipawns(20, bound: .lower), principalVariation: ["3c3d"])))
  await settle()

  #expect(controller.status == .searching)
  #expect(controller.candidates.map(\.multipv) == [1, 2])
  #expect(controller.candidates[0].score == .centipawns(-20, bound: .upper))
  #expect(controller.candidates[1].score == .centipawns(-30, bound: .upper))
  #expect(controller.evaluations[node]?.score == .centipawns(-20, bound: .upper))
  let variation = try #require(controller.addCandidateVariation())
  #expect(record.nodes.count == 2)
  #expect(controller.record[variation].position.ply == 2)
  #expect(controller.record[variation].parent == node)
}

@Test @MainActor func gameControllerHandlesPonderHitAndMiss() async throws {
  let hitClient = ScriptedEngineClient()
  let hitController = GameController(client: hitClient, timerInterval: nil)
  await hitController.start(engineSide: .sente, timeControl: shortTimeControl)
  await hitClient.send(.ready(name: "Engine", author: "", options: [ponderOption]))
  await settle()
  let first = try #require(await hitClient.calls().searches.first)
  await hitClient.send(
    .bestMove(
      searchID: first.searchID, .move("7g7f"), ponder: "3c3d", stopped: false))
  await settle()
  let ponder = try #require(await hitClient.calls().searches.last)
  #expect(ponder.mode == .ponder)
  #expect(ponder.moves == ["7g7f", "3c3d"])
  let humanMove = try Move(usi: "3c3d")
  #expect(await hitController.submitHumanMove(humanMove) == .accepted(hitController.game!.current))
  #expect(await hitClient.calls().ponderHits == [ponder.searchID])
  await hitClient.send(
    .bestMove(
      searchID: ponder.searchID, .move("2g2f"), ponder: nil, stopped: false))
  await settle()
  #expect(hitController.game?.position.ply == 3)

  let missClient = ScriptedEngineClient()
  let missController = GameController(client: missClient, timerInterval: nil)
  await missController.start(engineSide: .sente, timeControl: shortTimeControl)
  await missClient.send(.ready(name: "Engine", author: "", options: [ponderOption]))
  await settle()
  let engineMove = try #require(await missClient.calls().searches.first)
  await missClient.send(
    .bestMove(
      searchID: engineMove.searchID, .move("7g7f"), ponder: "3c3d", stopped: false))
  await settle()
  let oldPonder = try #require(await missClient.calls().searches.last)
  #expect(
    await missController.submitHumanMove(try Move(usi: "4c4d"))
      == .accepted(missController.game!.current))
  let stopping = await missClient.calls()
  #expect(stopping.stopped == [oldPonder.searchID])
  #expect(stopping.searches.last?.searchID == oldPonder.searchID)
  await missClient.send(
    .bestMove(
      searchID: oldPonder.searchID, .move("2g2f"), ponder: nil, stopped: true))
  await settle()
  let calls = await missClient.calls()
  #expect(calls.searches.last?.mode == .normal)
  #expect(calls.searches.last?.moves == ["7g7f", "4c4d"])
  #expect(missController.game?.position.ply == 2)
  await missClient.send(
    .bestMove(
      searchID: calls.searches.last!.searchID, .move("2g2f"), ponder: nil, stopped: false))
  await settle()
  #expect(missController.game?.position.ply == 3)
}

@Test @MainActor func clockStartsOnlyAfterEngineAcknowledgesTheGame() async throws {
  let clock = ManualClock()
  let client = ScriptedEngineClient(
    prepareResponse: .ready(name: "Engine", author: "", options: []), automaticallyStartGame: false)
  let controller = GameController(client: client, now: { clock.now }, timerInterval: nil)
  await controller.start(engineSide: .sente, timeControl: shortTimeControl)
  await settle()
  #expect(await client.calls().newGames == 1)
  clock.advance(.seconds(90))
  await controller.checkTimeout()
  #expect(controller.game?.clock.running == nil)
  #expect(await client.calls().searches.isEmpty)

  await client.send(.gameStarted)
  await settle()
  #expect(controller.game?.clock.deadline == clock.now + .seconds(2))
  #expect(await client.calls().searches.count == 1)
}

@Test @MainActor func engineBestmoveJustBeforeAndAtDeadline() async throws {
  let beforeClock = ManualClock()
  let beforeClient = ScriptedEngineClient()
  let before = GameController(client: beforeClient, now: { beforeClock.now }, timerInterval: nil)
  await before.start(engineSide: .sente, timeControl: shortTimeControl)
  await beforeClient.send(.ready(name: "Engine", author: "", options: []))
  await settle()
  let beforeSearch = try #require(await beforeClient.calls().searches.first)
  beforeClock.advance(.milliseconds(1_999))
  await beforeClient.send(
    .bestMove(
      searchID: beforeSearch.searchID, .move("7g7f"), ponder: nil, stopped: false))
  await settle()
  #expect(before.game?.result == nil)
  #expect(before.game?.position.ply == 1)

  let deadlineClock = ManualClock()
  let deadlineClient = ScriptedEngineClient()
  let deadline = GameController(
    client: deadlineClient, now: { deadlineClock.now }, timerInterval: nil)
  await deadline.start(engineSide: .sente, timeControl: shortTimeControl)
  await deadlineClient.send(.ready(name: "Engine", author: "", options: []))
  await settle()
  let deadlineSearch = try #require(await deadlineClient.calls().searches.first)
  let initialPosition = deadline.game!.position
  deadlineClock.advance(.milliseconds(2_000))
  await deadlineClient.send(
    .bestMove(
      searchID: deadlineSearch.searchID, .move("7g7f"), ponder: nil, stopped: false))
  await settle()
  #expect(deadline.game?.result == .timeout(loser: .sente))
  #expect(deadline.game?.position.sfen == initialPosition.sfen)
  #expect(await deadlineClient.calls().gameovers == [.lose])
}

@Test @MainActor func illegalEngineMovesAreNotAppliedAndInterruptGame() async throws {
  let cases: [(String, String)] = [
    ("4k4/9/9/9/9/9/4P4/9/4K4 b P 1", "P*5e"),
    ("4r4/9/9/9/4G4/9/9/9/4K4 b - 1", "5e4e"),
  ]
  for (sfen, illegalMove) in cases {
    let position = try Position(sfen: sfen)
    let client = ScriptedEngineClient()
    let controller = GameController(client: client, timerInterval: nil)
    await controller.start(
      engineSide: .sente, timeControl: shortTimeControl, initialPosition: position)
    await client.send(.ready(name: "Engine", author: "", options: []))
    await settle()
    let search = try #require(await client.calls().searches.first)
    await client.send(
      .bestMove(
        searchID: search.searchID, .move(illegalMove), ponder: nil, stopped: false))
    await settle()
    #expect(controller.game?.position.sfen == position.sfen)
    #expect(controller.game?.result == .interrupted(.engineProtocolError))
    #expect(await client.calls().gameovers.isEmpty)
  }
}

@Test @MainActor func lateBestmoveAfterResignAndDisconnectAreNotScored() async throws {
  let client = ScriptedEngineClient()
  let controller = GameController(client: client, timerInterval: nil)
  await controller.start(engineSide: .sente, timeControl: shortTimeControl)
  await client.send(.ready(name: "Engine", author: "", options: [ponderOption]))
  await settle()
  let first = try #require(await client.calls().searches.first)
  await client.send(
    .bestMove(
      searchID: first.searchID, .move("7g7f"), ponder: "3c3d", stopped: false))
  await settle()
  let ponder = try #require(await client.calls().searches.last)
  #expect(await controller.resign())
  #expect(await client.calls().gameovers.isEmpty)
  #expect(await client.calls().stopped == [ponder.searchID])
  await client.send(
    .bestMove(
      searchID: ponder.searchID, .move("4c4d"), ponder: nil, stopped: true))
  await settle()
  #expect(await client.calls().gameovers == [.win])
  #expect(controller.game?.result == .resignation(loser: .gote))
  #expect(controller.game?.position.ply == 1)

  let disconnectedClient = ScriptedEngineClient()
  let disconnected = GameController(client: disconnectedClient, timerInterval: nil)
  await disconnected.start(engineSide: .sente, timeControl: shortTimeControl)
  await disconnectedClient.send(.ready(name: "Engine", author: "", options: []))
  await settle()
  await disconnectedClient.send(.closed(reason: "EOF"))
  await settle()
  #expect(disconnected.game?.result == .interrupted(.disconnected))
  #expect(disconnected.status == .disconnected)
  #expect(await disconnectedClient.calls().gameovers.isEmpty)
}

@Test @MainActor func gameoverIsReportedFromEngineViewAndNavigationDoesNotMoveGame() async throws {
  let client = ScriptedEngineClient()
  let controller = GameController(client: client, timerInterval: nil)
  await controller.start(engineSide: .gote, timeControl: shortTimeControl)
  await client.send(.ready(name: "Engine", author: "", options: []))
  await settle()
  let move = try Move(usi: "7g7f")
  #expect(await controller.submitHumanMove(move) == .accepted(controller.game!.current))
  let engineSearch = try #require(await client.calls().searches.first)
  await client.send(
    .bestMove(
      searchID: engineSearch.searchID, .move("3c3d"), ponder: nil, stopped: false))
  await settle()
  let current = controller.game!.current
  controller.navigate(to: GameRecord.rootID)
  #expect(controller.viewedNodeID == GameRecord.rootID)
  #expect(controller.game?.current == current)
  controller.returnToGame()
  #expect(controller.viewedNodeID == current)
  #expect(await controller.resign())
  #expect(await client.calls().gameovers == [.win])
}

@Test @MainActor func pieceSoundFollowsOnlyMovesThatChangeTheLiveBoard() async throws {
  let (model, sound) = try makeSoundTestModel()
  let client = ScriptedEngineClient()
  let controller = GameController(client: client, timerInterval: nil)
  model.gameController = controller
  model.liveRecordID = model.activeRecordID
  await controller.start(engineSide: .sente, timeControl: shortTimeControl)
  await client.send(.ready(name: "Engine", author: "", options: []))
  await settle()

  let first = try #require(await client.calls().searches.first)
  await client.send(.bestMove(searchID: first.searchID, .move("7g7f"), ponder: nil, stopped: false))
  await settle()
  model.syncLiveRecord()
  #expect(sound.count == 1)

  model.selectSquare(Square(file: 3, rank: 3))
  model.selectSquare(Square(file: 3, rank: 4))
  await settle()
  model.syncLiveRecord()
  #expect(controller.game?.position.ply == 2)
  #expect(sound.count == 2)

  let second = try #require(await client.calls().searches.last)
  await client.send(
    .bestMove(searchID: second.searchID, .move("2g2f"), ponder: nil, stopped: false))
  await settle()
  model.syncLiveRecord()
  #expect(sound.count == 3)

  // Resigning adds a record entry but places no piece; a late bestmove changes nothing.
  #expect(await controller.resign())
  model.syncLiveRecord()
  await client.send(
    .bestMove(searchID: second.searchID, .move("8c8d"), ponder: nil, stopped: false))
  await settle()
  model.syncLiveRecord()
  #expect(controller.game?.position.ply == 3)
  #expect(sound.count == 3)
}

@Test @MainActor func pieceSoundPlaysForTheMoveThatEndsTheGame() async throws {
  let (model, sound) = try makeSoundTestModel()
  let controller = GameController(timerInterval: nil)
  model.gameController = controller
  model.liveRecordID = model.activeRecordID
  await controller.start(
    engineSide: nil, timeControl: shortTimeControl,
    initialPosition: try Position(sfen: "4k4/9/4P4/9/9/9/9/9/4K4 b G 1"))
  model.syncLiveRecord()

  model.selectHandPiece(.gold)
  model.selectSquare(Square(file: 5, rank: 2))
  await settle()
  model.syncLiveRecord()

  #expect(controller.game?.result == .checkmate(winner: .sente))
  #expect(sound.count == 1)
}

private let shortTimeControl = TimeControl(mainMilliseconds: 1_000, byoyomiMilliseconds: 1_000)
private let ponderOption = USIOption(name: "USI_Ponder", type: .check, defaultValue: "true")

private struct Calls: Sendable {
  var searches: [EngineSearch] = []
  var stopped: [String] = []
  var ponderHits: [String] = []
  var gameovers: [USIGameover] = []
  var prepared = 0
  var newGames = 0
}

private actor ScriptedEngineClient: EngineClient {
  nonisolated let events: AsyncStream<EngineClientEvent>
  private let continuation: AsyncStream<EngineClientEvent>.Continuation
  private var recorded = Calls()
  private var activeSearchID: String?

  private let prepareResponse: EngineClientEvent?
  private let automaticallyStartGame: Bool

  init(prepareResponse: EngineClientEvent? = nil, automaticallyStartGame: Bool = true) {
    self.prepareResponse = prepareResponse
    self.automaticallyStartGame = automaticallyStartGame
    let pair = AsyncStream<EngineClientEvent>.makeStream()
    events = pair.stream
    continuation = pair.continuation
  }

  func prepare() async {
    recorded.prepared += 1
    if let prepareResponse { continuation.yield(prepareResponse) }
  }
  func setOptions(_ values: [String: String]) async {}
  func newGame() async {
    recorded.newGames += 1
    if automaticallyStartGame { continuation.yield(.gameStarted) }
  }
  func go(_ search: EngineSearch) async {
    if let activeSearchID, !recorded.stopped.contains(activeSearchID) {
      recorded.stopped.append(activeSearchID)
    }
    recorded.searches.append(search)
    activeSearchID = search.searchID
  }
  func stop(searchID: String) async { recorded.stopped.append(searchID) }
  func ponderHit(searchID: String) async { recorded.ponderHits.append(searchID) }
  func gameover(_ result: USIGameover) async { recorded.gameovers.append(result) }
  func quit() async { continuation.finish() }
  func send(_ event: EngineClientEvent) {
    switch event {
    case .bestMove(let searchID, _, _, _):
      if activeSearchID == searchID { activeSearchID = nil }
    case .searchFailed(let searchID, _):
      if activeSearchID == searchID { activeSearchID = nil }
    case .closed: activeSearchID = nil
    default: break
    }
    continuation.yield(event)
  }
  func calls() -> Calls { recorded }
}

private final class ManualClock: @unchecked Sendable {
  private let lock = NSLock()
  private var instant = ContinuousClock().now

  var now: Game.Instant { lock.withLock { instant } }

  func advance(_ duration: Duration) {
    lock.withLock { instant += duration }
  }
}

@MainActor private func settle() async {
  for _ in 0..<20 { await Task.yield() }
}

/// The game clock ticks every few milliseconds; observers of `game` (the live game bar and its
/// 対局操作 menu) must only hear about it when something changed, or the menu is rebuilt under
/// the user's finger and its items cannot be tapped.
@Test @MainActor func clockTicksDoNotNotifyGameObserversUntilTimeRunsOut() async throws {
  let clock = ManualClock()
  let controller = GameController(now: { clock.now }, timerInterval: .milliseconds(5))
  await controller.start(engineSide: nil, timeControl: shortTimeControl)
  let changed = ChangeFlag()
  withObservationTracking {
    _ = controller.game
  } onChange: {
    changed.set()
  }

  try await Task.sleep(for: .milliseconds(100))
  #expect(!changed.isSet)

  clock.advance(.seconds(3))
  for _ in 0..<200 where controller.game?.result == nil {
    try await Task.sleep(for: .milliseconds(5))
  }
  #expect(changed.isSet)
  #expect(controller.game?.result == .timeout(loser: .sente))
}

@Test @MainActor func japaneseLineAtSpecialNodeUsesPreviousRealMove() async throws {
  // 投了ノードは直前の局面を引き継ぐだけなので、「同」の判定は直前の実手の到達地点を使う。
  let client = ScriptedEngineClient(
    prepareResponse: .ready(name: "Engine", author: "", options: []))
  let controller = AnalysisController(client: client)
  var record = GameRecord()
  var node = try record.append(.move(Move(usi: "7g7f")), to: GameRecord.rootID)
  node = try record.append(.move(Move(usi: "3c3d")), to: node)
  node = try record.append(.move(Move(usi: "8h2b+")), to: node)
  let end = try record.append(.special(.resign), to: node)

  await controller.analyze(record: record, node: end)
  let searchID = try #require(await client.calls().searches.last?.searchID)
  await client.send(
    .info(
      searchID: searchID,
      USIInfo(multiPV: 1, score: .centipawns(50, bound: .none), principalVariation: ["3a2b"])))
  await settle()

  let candidate = try #require(controller.candidates.first)
  #expect(controller.japaneseLine(candidate).first == "△同　銀")
}

private final class ChangeFlag: @unchecked Sendable {
  private let lock = NSLock()
  private var value = false

  var isSet: Bool { lock.withLock { value } }
  func set() { lock.withLock { value = true } }
}
