import Observation
import ShogiCore
import USIEngine

@MainActor @Observable
public final class GameController {
  public enum Status: Sendable, Equatable {
    case idle
    case starting
    case playing
    case finished
    case interrupted
    case disconnected
  }

  public private(set) var game: Game?
  public private(set) var viewedNodeID: RecordNode.ID = GameRecord.rootID
  public private(set) var status: Status = .idle
  public private(set) var statusMessage = ""

  private let client: (any EngineClient)?
  private let now: @Sendable () -> Game.Instant
  private let timerInterval: Duration?
  private var eventTask: Task<Void, Never>?
  private var timerTask: Task<Void, Never>?
  private var engineSide: Color?
  private var ponderEnabled = false
  private var awaitingGameStarted = false
  private var activeSearchID: String?
  private var activeMode: EngineSearchMode?
  private var ponderPrediction: String?
  private var ponderWasHit = false
  private var drainingPonder = false
  private var pendingGameover: USIGameover?
  private var connectionGeneration = 0
  private var searchGeneration = 0

  public init(
    client: (any EngineClient)? = nil,
    now: @escaping @Sendable () -> Game.Instant = { ContinuousClock().now },
    timerInterval: Duration? = .milliseconds(50)
  ) {
    self.client = client
    self.now = now
    self.timerInterval = timerInterval
    if let client {
      eventTask = Task { [weak self, events = client.events] in
        for await event in events {
          guard let self else { return }
          await self.receive(event)
        }
      }
    }
  }

  public func start(
    engineSide: Color?, timeControl: TimeControl, initialPosition: Position = .startpos
  ) async {
    timerTask?.cancel()
    self.engineSide = engineSide
    game = Game(
      sente: engineSide == .sente ? .engine : .human,
      gote: engineSide == .gote ? .engine : .human,
      timeControl: timeControl, initialPosition: initialPosition)
    viewedNodeID = GameRecord.rootID
    activeSearchID = nil
    awaitingGameStarted = false
    activeMode = nil
    ponderPrediction = nil
    ponderWasHit = false
    drainingPonder = false
    pendingGameover = nil
    searchGeneration += 1
    statusMessage = ""
    if engineSide == nil {
      game?.start(at: now())
      status = .playing
      statusMessage = "対局中"
      startTimer()
    } else {
      status = .starting
      statusMessage = "エンジンの準備中"
      await client?.prepare()
    }
  }

  @discardableResult
  public func submitHumanMove(_ move: Move, at instant: Game.Instant? = nil) async -> MoveSubmission
  {
    guard var game else { return .ignoredAfterEnd }
    guard game.player(game.sideToMove) == .human else {
      statusMessage = "現在はあなたの手番ではありません。"
      return .notYourTurn
    }
    let result = game.submit(move, by: game.sideToMove, at: instant ?? now())
    self.game = game
    switch result {
    case .accepted:
      viewedNodeID = game.current
      statusMessage = ""
      if game.result != nil {
        await finishDecidedGame()
      } else {
        await continueAfterHumanMove(move)
      }
    case .rejected(let error):
      statusMessage = "その指し手はできません: \(error)"
    case .notYourTurn:
      statusMessage = "現在はあなたの手番ではありません。"
    case .timedOut:
      await finishDecidedGame()
    case .ignoredAfterEnd:
      statusMessage = "対局は終了しています。"
    }
    return result
  }

  @discardableResult
  public func resign(at instant: Game.Instant? = nil) async -> Bool {
    guard var game else { return false }
    guard game.player(game.sideToMove) == .human else {
      statusMessage = "相手の手番中は投了できません。"
      return false
    }
    let resigned = game.resign(game.sideToMove, at: instant ?? now())
    self.game = game
    if resigned || game.result != nil {
      await finishDecidedGame()
      return resigned
    }
    return false
  }

  @discardableResult
  public func declareWin(at instant: Game.Instant? = nil) async -> Bool {
    guard var game else { return false }
    guard game.player(game.sideToMove) == .human else {
      statusMessage = "現在はあなたの手番ではありません。"
      return false
    }
    let declared = game.declareWin(game.sideToMove, at: instant ?? now())
    self.game = game
    if declared || game.result != nil {
      await finishDecidedGame()
    } else {
      statusMessage = "入玉宣言の条件を満たしていません。"
    }
    return declared
  }

  public func abort(at instant: Game.Instant? = nil) async {
    guard var game, game.result == nil else { return }
    activeSearchID = nil
    activeMode = nil
    game.interrupt(.userAbort, at: instant ?? now())
    self.game = game
    timerTask?.cancel()
    status = .interrupted
    statusMessage = "対局を中断しました。"
    await client?.quit()
  }

  public func checkTimeout(at instant: Game.Instant? = nil) async {
    guard var game, game.result == nil else { return }
    game.checkTimeout(at: instant ?? now())
    // Called every timer tick: assign only on timeout so observers (the game bar and its menu)
    // are not invalidated many times a second.
    guard game.result != nil else { return }
    self.game = game
    await finishDecidedGame()
  }

  public func navigate(to node: RecordNode.ID) {
    guard let game, game.record.nodes.indices.contains(node) else { return }
    viewedNodeID = node
  }

  public func returnToGame() {
    viewedNodeID = game?.current ?? GameRecord.rootID
  }

  private func receive(_ event: EngineClientEvent) async {
    switch event {
    case .ready(_, _, let options):
      ponderEnabled =
        options.first(where: { $0.name == "USI_Ponder" })?.defaultValue?.lowercased() == "true"
      guard status == .starting, !awaitingGameStarted else { return }
      awaitingGameStarted = true
      await client?.newGame()
    case .gameStarted:
      guard status == .starting, awaitingGameStarted, var game, game.result == nil else { return }
      awaitingGameStarted = false
      game.start(at: now())
      self.game = game
      status = .playing
      statusMessage = "対局中"
      startTimer()
      if game.player(game.sideToMove) == .engine { await startSearch(.normal, prediction: nil) }
    case .bestMove(let searchID, let bestMove, let ponder, _):
      guard searchID == activeSearchID, let currentGame = game else { return }
      if let pendingGameover {
        self.pendingGameover = nil
        activeSearchID = nil
        await finishEngineGame(pendingGameover)
        return
      }
      if drainingPonder {
        drainingPonder = false
        activeSearchID = nil
        guard currentGame.result == nil else { return }
        await startSearch(.normal, prediction: nil)
        return
      }
      guard currentGame.result == nil else { return }
      var game = currentGame
      if activeMode == .ponder && !ponderWasHit { return }
      activeSearchID = nil
      activeMode = nil
      ponderPrediction = nil
      ponderWasHit = false
      switch bestMove {
      case .move(let text):
        guard let move = try? Move(usi: text) else {
          game.interrupt(.engineProtocolError, at: now())
          self.game = game
          statusMessage = "エンジンが不正な指し手を返しました。"
          await finishDecidedGame()
          return
        }
        let side = game.sideToMove
        let result = game.submit(move, by: side, at: now())
        self.game = game
        switch result {
        case .accepted:
          viewedNodeID = game.current
          if game.result != nil {
            await finishDecidedGame()
          } else if game.player(game.sideToMove) == .engine {
            await startSearch(.normal, prediction: nil)
          } else if let ponder, ponderEnabled, isLegalPonder(ponder, in: game) {
            await startSearch(.ponder, prediction: ponder)
          }
        case .rejected:
          statusMessage = "エンジンの指し手が反則です。対局を中断しました。"
          await finishDecidedGame()
        case .timedOut:
          statusMessage = "時間切れです。"
          await finishDecidedGame()
        case .notYourTurn, .ignoredAfterEnd:
          break
        }
      case .resign:
        _ = game.resign(game.sideToMove, at: now())
        self.game = game
        await finishDecidedGame()
      case .win:
        _ = game.declareWin(game.sideToMove, at: now())
        self.game = game
        await finishDecidedGame()
      }
    case .searchFailed(let searchID, let message):
      guard searchID == activeSearchID, var game else { return }
      if pendingGameover != nil {
        pendingGameover = nil
        activeSearchID = nil
        statusMessage = "終局をエンジンに通知できませんでした: \(message)"
        await client?.quit()
        return
      }
      guard game.result == nil else { return }
      activeSearchID = nil
      activeMode = nil
      game.interrupt(.engineCrashed, at: now())
      self.game = game
      timerTask?.cancel()
      status = .interrupted
      statusMessage = "エンジンが停止しました: \(message)"
      await client?.quit()
    case .closed(let reason):
      pendingGameover = nil
      connectionGeneration += 1
      activeSearchID = nil
      activeMode = nil
      if var game, game.result == nil {
        game.interrupt(.disconnected, at: now())
        self.game = game
        timerTask?.cancel()
        status = .disconnected
        statusMessage = "エンジンとの接続が切れました: \(reason)"
      } else if game == nil {
        status = .disconnected
        statusMessage = "エンジンとの接続が切れました: \(reason)"
      }
    case .requestError(_, let message):
      statusMessage = "エンジン要求エラー: \(message)"
      if var game, game.result == nil {
        game.interrupt(.engineProtocolError, at: now())
        self.game = game
        timerTask?.cancel()
        activeSearchID = nil
        status = .interrupted
        await client?.quit()
      }
    case .info: break
    }
  }

  private func continueAfterHumanMove(_ move: Move) async {
    guard let game else { return }
    if activeMode == .ponder, let oldSearchID = activeSearchID {
      if move.usi == ponderPrediction {
        ponderWasHit = true
        await client?.ponderHit(searchID: oldSearchID)
      } else {
        drainingPonder = true
        await client?.stop(searchID: oldSearchID)
      }
    } else if game.player(game.sideToMove) == .engine {
      await startSearch(.normal, prediction: nil)
    }
  }

  private func startSearch(_ mode: EngineSearchMode, prediction: String?) async {
    guard let game else { return }
    searchGeneration += 1
    let searchID = "game-\(connectionGeneration)-\(game.current)-\(searchGeneration)"
    activeSearchID = searchID
    activeMode = mode
    ponderPrediction = prediction
    ponderWasHit = false
    let base: USIPositionBase =
      game.record.initialPosition.sfen == Position.startpos.sfen
      ? .startPosition : .sfen(game.record.initialPosition.sfen)
    var moves = game.record.path(to: game.current).compactMap { id -> String? in
      guard case .move(let move) = game.record[id].move else { return nil }
      return move.usi
    }
    if let prediction { moves.append(prediction) }
    let remaining = game.clock.remainingMain(at: now())
    await client?.go(
      EngineSearch(
        searchID: searchID, position: base, moves: moves, mode: mode,
        clock: USIClockSnapshot(
          btime: remaining.sente, wtime: remaining.gote,
          byoyomi: game.clock.control.byoyomiMilliseconds)))
  }

  private func isLegalPonder(_ text: String, in game: Game) -> Bool {
    guard let move = try? Move(usi: text) else { return false }
    return game.position.isLegal(move)
  }

  private func finishDecidedGame() async {
    guard let game, let result = game.result else { return }
    timerTask?.cancel()
    viewedNodeID = game.current
    switch result {
    case .interrupted(let reason):
      status = reason == .disconnected ? .disconnected : .interrupted
      statusMessage =
        reason == .engineProtocolError
        ? "エンジンのプロトコル違反で対局を中断しました。" : "対局を中断しました。"
      await client?.quit()
    default:
      status = .finished
      statusMessage = "対局終了"
      if let engineSide, let value = result.usiGameover(for: engineSide),
        let gameover = USIGameover(rawValue: value)
      {
        if let searchID = activeSearchID {
          pendingGameover = gameover
          if !drainingPonder { await client?.stop(searchID: searchID) }
        } else {
          await finishEngineGame(gameover)
        }
      }
    }
  }

  private func finishEngineGame(_ result: USIGameover) async {
    await client?.gameover(result)
    await client?.quit()
  }

  private func startTimer() {
    guard let timerInterval else { return }
    timerTask?.cancel()
    timerTask = Task { [weak self] in
      while !Task.isCancelled {
        do { try await Task.sleep(for: timerInterval) } catch { return }
        guard let self else { return }
        await self.checkTimeout()
      }
    }
  }
}
