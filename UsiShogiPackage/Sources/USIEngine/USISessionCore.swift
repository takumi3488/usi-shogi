import Foundation

public enum USISessionState: String, Sendable, Equatable {
  case notStarted
  case waitUsiOK
  case configuring
  case waitReadyOK
  case ready
  case thinking
  case pondering
  case analyzing
  case stopping
  case crashed
  case quit
}

public enum USIGameState: String, Sendable, Equatable {
  case setup
  case playing
  case ended
}

public enum USIPlayer: Sendable, Equatable {
  case human
  case engine
}

public enum USIGameResult: Sendable, Equatable {
  case none
  case resignation(loser: USISide)
  case timeout(loser: USISide)
  case checkmate(winner: USISide)
  case declaredWin(winner: USISide)
  case draw
  case engineCrashAbort
  case userAbort
}

public enum USISearchMode: Sendable, Equatable {
  case normal
  case ponder
  case analysis
}

public struct USIClockSnapshot: Sendable, Equatable {
  public let btime: Int64
  public let wtime: Int64
  public let byoyomi: Int64

  public init(btime: Int64, wtime: Int64, byoyomi: Int64) {
    self.btime = btime
    self.wtime = wtime
    self.byoyomi = byoyomi
  }
}

public struct USISearchRequest: Sendable, Equatable {
  public let mode: USISearchMode
  public let position: USIPosition
  public let positionId: Int
  public let sideToMove: USISide
  public let clock: USIClockSnapshot

  public init(
    mode: USISearchMode,
    position: USIPosition,
    positionId: Int,
    sideToMove: USISide,
    clock: USIClockSnapshot = .init(btime: 0, wtime: 0, byoyomi: 0)
  ) {
    self.mode = mode
    self.position = position
    self.positionId = positionId
    self.sideToMove = sideToMove
    self.clock = clock
  }
}

public enum USIOptionSetting: Sendable, Equatable {
  case value(String)
  case button
}

public enum USISessionEvent: Sendable {
  case start
  case engineMessage(USIEngineMessage)
  case prepare(options: [String: USIOptionSetting])
  case newGame
  case startGame(sente: USIPlayer, gote: USIPlayer, first: USISide)
  case humanMove
  case search(USISearchRequest)
  case ponderHit(positionId: Int)
  case ponderMiss(USISearchRequest)
  case analysisPositionChange(USISearchRequest)
  case stop
  case clockTick
  case finishGame(USIGameResult)
  case sendGameover
  case crash
  case restart
  case quit
}

public enum USISessionNotice: Sendable, Equatable {
  case engineName(String)
  case engineAuthor(String)
  case option(USIOption)
  case info(searchId: Int, positionId: Int, USIInfo)
  case bestMove(searchId: Int, positionId: Int, USIBestMove, ponder: String?, accepted: Bool)
  case diagnostic(String)
}

public struct USISessionTransition: Sendable {
  public let commands: [USICommand]
  public let notices: [USISessionNotice]

  public init(commands: [USICommand] = [], notices: [USISessionNotice] = []) {
    self.commands = commands
    self.notices = notices
  }
}

public struct USISessionSnapshot: Sendable, Equatable {
  public fileprivate(set) var session: USISessionState = .notStarted
  public fileprivate(set) var game: USIGameState = .setup
  public fileprivate(set) var gameResult: USIGameResult = .none
  public fileprivate(set) var gameoverPending = false
  public fileprivate(set) var sentePlayer: USIPlayer = .human
  public fileprivate(set) var gotePlayer: USIPlayer = .engine
  public fileprivate(set) var side: USISide = .sente
  public fileprivate(set) var ply = 0
  public fileprivate(set) var positionId = 0
  public fileprivate(set) var senteMain = 1
  public fileprivate(set) var goteMain = 1
  public fileprivate(set) var senteByoyomi = 2
  public fileprivate(set) var goteByoyomi = 2
  public fileprivate(set) var prepared = false
  public fileprivate(set) var readyAcknowledged = false
  public fileprivate(set) var searchMode: USISearchMode?
  public fileprivate(set) var outstanding = false
  public fileprivate(set) var searchId = 0
  public fileprivate(set) var searchPositionId = 0
  public fileprivate(set) var discardPending = false
  public fileprivate(set) var restartRequest: USISearchRequest?
  public fileprivate(set) var ponderOffered = false
  public fileprivate(set) var displayedInfo = false
  public fileprivate(set) var displayedInfoPositionId = 0
  public fileprivate(set) var goIssued = 0
  public fileprivate(set) var resolvedSearches = 0
  public fileprivate(set) var acceptedBestmoves = 0
  public fileprivate(set) var discardedBestmoves = 0
  public fileprivate(set) var readyOKCount = 0

  public var isTerminal: Bool { session == .crashed || session == .quit }
}

public struct USISessionCore: Sendable {
  public private(set) var state = USISessionSnapshot()
  public private(set) var engineName: String?
  public private(set) var engineAuthor: String?
  public private(set) var options: [String: USIOption] = [:]
  private var activeSearch: USISearchRequest?

  public init() {}

  @discardableResult
  public mutating func handle(_ event: USISessionEvent) -> USISessionTransition {
    switch event {
    case .start:
      guard state.session == .notStarted else { return ignored("usi already started") }
      state.session = .waitUsiOK
      return .init(commands: [.usi])

    case .engineMessage(let message):
      return handleEngineMessage(message)

    case .prepare(let settings):
      guard state.session == .configuring || state.session == .ready,
        !state.outstanding, state.game != .playing, !state.isTerminal
      else { return ignored("prepare requires an idle engine outside a game") }
      var commands = settings.keys.sorted().compactMap { name -> USICommand? in
        guard let setting = settings[name] else { return nil }
        switch setting {
        case .value(let value): return .setOption(name: name, value: value)
        case .button: return .setOption(name: name, value: nil)
        }
      }
      commands.append(.isReady)
      state.session = .waitReadyOK
      state.readyAcknowledged = false
      state.prepared = false
      return .init(commands: commands)

    case .newGame:
      guard state.session == .ready, state.readyAcknowledged, !state.outstanding,
        state.game != .playing, !state.gameoverPending
      else { return ignored("new game requires ready engine") }
      state.prepared = true
      state.game = .setup
      state.gameResult = .none
      state.sentePlayer = .human
      state.gotePlayer = .engine
      state.side = .sente
      state.ply = 0
      state.positionId = 0
      state.senteMain = 1
      state.goteMain = 1
      state.senteByoyomi = 2
      state.goteByoyomi = 2
      state.ponderOffered = false
      state.displayedInfo = false
      state.restartRequest = nil
      return .init(commands: [.newGame])

    case .startGame(let sente, let gote, let first):
      guard state.game == .setup, !state.outstanding,
        (sente == .human && gote == .human)
          || (state.session == .ready && state.readyAcknowledged && state.prepared)
      else { return ignored("game cannot start before engine preparation") }
      state.game = .playing
      state.gameResult = .none
      state.sentePlayer = sente
      state.gotePlayer = gote
      state.side = first
      state.restartRequest = nil
      return .init()

    case .humanMove:
      guard state.game == .playing, player(at: state.side) == .human, !state.outstanding
      else { return ignored("human move is not currently allowed") }
      advanceTurn()
      return .init()

    case .search(let request):
      return beginSearch(request)

    case .ponderHit(let positionId):
      guard state.session == .pondering, state.outstanding,
        let request = activeSearch, request.mode == .ponder,
        request.positionId == positionId
      else { return ignored("ponder hit does not match the active predicted position") }
      state.displayedInfo = false
      state.positionId = positionId
      state.side = opposite(state.side)
      state.ply += 1
      resetByoyomi(for: opposite(state.side))
      state.session = .thinking
      state.searchMode = .normal
      activeSearch = USISearchRequest(
        mode: .normal,
        position: request.position,
        positionId: positionId,
        sideToMove: request.sideToMove,
        clock: request.clock
      )
      return .init(commands: [.ponderHit])

    case .ponderMiss(let request):
      guard state.session == .pondering, state.outstanding, request.mode == .normal
      else { return ignored("ponder miss requires a ponder search") }
      resetByoyomi(for: state.side)
      state.positionId = request.positionId
      state.displayedInfo = false
      state.side = request.sideToMove
      state.ply += 1
      state.session = .stopping
      state.discardPending = true
      state.restartRequest = request
      state.ponderOffered = false
      return .init(commands: [.stop])

    case .analysisPositionChange(let request):
      guard request.mode == .analysis,
        (state.session == .analyzing && state.outstanding)
          || (state.session == .stopping && state.searchMode == .analysis && state.outstanding)
      else { return ignored("analysis position change requires an active analysis") }
      state.positionId = request.positionId
      state.displayedInfo = false
      state.restartRequest = request
      state.discardPending = true
      if state.session == .analyzing {
        state.session = .stopping
        return .init(commands: [.stop])
      }
      return .init()

    case .stop:
      guard state.outstanding,
        state.session == .thinking || state.session == .pondering || state.session == .analyzing
      else { return ignored("there is no running search to stop") }
      state.session = .stopping
      state.discardPending = state.searchMode != .normal || state.game == .ended
      return .init(commands: [.stop])

    case .clockTick:
      return tickClock()

    case .finishGame(let result):
      guard state.game == .playing, result != .none, result != .engineCrashAbort
      else { return ignored("game result is not a decided outcome") }
      let stop = state.outstanding && state.session != .stopping
      endGame(result)
      return .init(commands: stop ? [.stop] : [])

    case .sendGameover:
      guard state.session == .ready, state.gameoverPending, !state.outstanding,
        !state.isTerminal
      else { return ignored("gameover requires a decided game and idle engine") }
      let result = gameoverResult()
      guard let result else { return ignored("no engine gameover outcome is available") }
      state.gameoverPending = false
      state.prepared = false
      state.readyAcknowledged = false
      return .init(commands: [.gameover(result)])

    case .crash:
      guard !state.isTerminal, state.session != .notStarted else {
        return ignored("engine is not running")
      }
      if state.game == .playing, hasEnginePlayer {
        state.game = .ended
        state.gameResult = .engineCrashAbort
      }
      state.gameoverPending = false
      if state.outstanding { state.resolvedSearches += 1 }
      clearSearch()
      state.session = .crashed
      return .init()

    case .restart:
      guard state.session == .crashed else { return ignored("restart requires a crashed engine") }
      state.session = .notStarted
      state.prepared = false
      state.readyAcknowledged = false
      state.gameoverPending = false
      return .init()

    case .quit:
      guard state.session != .notStarted, !state.isTerminal else {
        return ignored("engine already stopped")
      }
      state.gameoverPending = false
      if state.outstanding { state.resolvedSearches += 1 }
      clearSearch()
      state.session = .quit
      return .init(commands: [.quit])
    }
  }

  public var combinedInvariant: Bool {
    let searching =
      state.session == .thinking || state.session == .pondering || state.session == .analyzing
      || state.session == .stopping
    return state.goIssued == state.resolvedSearches + (state.outstanding ? 1 : 0)
      && state.outstanding == searching
      && state.acceptedBestmoves <= state.goIssued
      && state.acceptedBestmoves + state.discardedBestmoves <= state.resolvedSearches
      && (!state.outstanding || state.readyAcknowledged)
      && (state.goIssued == 0 || state.readyOKCount > 0)
      && (state.game != .ended) == (state.gameResult == .none)
      && (!state.gameoverPending
        || (state.game == .ended && hasEnginePlayer && !state.isTerminal
          && state.gameResult != .userAbort && state.gameResult != .engineCrashAbort))
      && (state.outstanding || state.searchMode == nil)
      && (state.outstanding || !state.discardPending)
      && (!state.displayedInfo || state.displayedInfoPositionId == state.positionId)
      && state.senteMain >= 0 && state.senteMain <= 1
      && state.goteMain >= 0 && state.goteMain <= 1
      && state.senteByoyomi >= 0 && state.senteByoyomi <= 2
      && state.goteByoyomi >= 0 && state.goteByoyomi <= 2
  }

  private mutating func handleEngineMessage(_ message: USIEngineMessage) -> USISessionTransition {
    switch message {
    case .idName(let value):
      engineName = value
      return .init(notices: [.engineName(value)])
    case .idAuthor(let value):
      engineAuthor = value
      return .init(notices: [.engineAuthor(value)])
    case .option(let option):
      options[option.name] = option
      return .init(notices: [.option(option)])
    case .usiOK:
      guard state.session == .waitUsiOK else { return ignored("unexpected usiok") }
      state.session = .configuring
      return .init()
    case .readyOK:
      guard state.session == .waitReadyOK else { return ignored("unexpected readyok") }
      state.session = .ready
      state.readyAcknowledged = true
      state.readyOKCount += 1
      return .init()
    case .info(let info):
      guard state.outstanding, !state.discardPending,
        state.searchPositionId == state.positionId
      else { return ignored("stale or unsolicited info") }
      guard let activeSearch else { return ignored("info has no active search") }
      let converted = info.withSentePerspective(sideToMove: activeSearch.sideToMove)
      state.displayedInfo = true
      state.displayedInfoPositionId = state.searchPositionId
      return .init(notices: [
        .info(searchId: state.searchId, positionId: state.searchPositionId, converted)
      ])
    case .string(let value):
      return .init(notices: [.diagnostic(value)])
    case .bestMove(let move, let ponder):
      return handleBestMove(move, ponder: ponder)
    }
  }

  private mutating func handleBestMove(_ move: USIBestMove, ponder: String?) -> USISessionTransition
  {
    guard state.outstanding else {
      return .init(notices: [.diagnostic("ignored bestmove while idle")])
    }
    guard state.session == .stopping || state.session == .thinking else {
      return .init(notices: [.diagnostic("ignored bestmove before stop or ponderhit")])
    }
    guard !state.discardPending, state.searchPositionId == state.positionId,
      state.game != .ended
    else {
      let searchId = state.searchId
      let positionId = state.searchPositionId
      state.discardedBestmoves += 1
      state.resolvedSearches += 1
      clearSearch()
      state.session = .ready
      var commands: [USICommand] = []
      if let restart = state.restartRequest {
        state.restartRequest = nil
        commands = beginSearch(restart).commands
      }
      return .init(
        commands: commands,
        notices: [
          .bestMove(
            searchId: searchId, positionId: positionId, move, ponder: ponder, accepted: false)
        ]
      )
    }

    let searchId = state.searchId
    let positionId = state.searchPositionId
    state.acceptedBestmoves += 1
    state.resolvedSearches += 1
    switch move {
    case .move:
      state.ponderOffered = ponder != nil && player(at: opposite(state.side)) == .human
      if state.game == .playing { advanceTurn() }
    case .resign:
      if state.game == .playing {
        state.game = .ended
        state.gameResult = .resignation(loser: state.side)
        state.gameoverPending = true
      }
    case .win:
      if state.game == .playing {
        state.game = .ended
        state.gameResult = .declaredWin(winner: state.side)
        state.gameoverPending = true
      }
    }
    clearSearch()
    state.session = .ready
    return .init(notices: [
      .bestMove(searchId: searchId, positionId: positionId, move, ponder: ponder, accepted: true)
    ])
  }

  private mutating func beginSearch(_ request: USISearchRequest) -> USISessionTransition {
    guard state.session == .ready, state.readyAcknowledged, state.prepared,
      !state.outstanding, !state.gameoverPending,
      request.modeAllowed(
        game: state.game,
        playerToMove: player(at: state.side),
        ponderOffered: state.ponderOffered
      )
    else { return ignored("search cannot start in the current state") }
    state.searchId += 1
    state.goIssued += 1
    state.searchMode = request.mode
    state.searchPositionId = request.positionId
    state.outstanding = true
    state.discardPending = false
    state.session =
      switch request.mode {
      case .normal: .thinking
      case .ponder: .pondering
      case .analysis: .analyzing
      }
    state.ponderOffered = false
    activeSearch = request
    return .init(commands: [
      .position(request.position),
      command(for: request),
    ])
  }

  private mutating func tickClock() -> USISessionTransition {
    guard state.game == .playing else { return ignored("clock is not running") }
    let side = state.side
    let main = side == .sente ? state.senteMain : state.goteMain
    let byoyomi = side == .sente ? state.senteByoyomi : state.goteByoyomi
    if main > 0 {
      if side == .sente { state.senteMain -= 1 } else { state.goteMain -= 1 }
      return .init()
    }
    if byoyomi > 1 {
      if side == .sente { state.senteByoyomi -= 1 } else { state.goteByoyomi -= 1 }
      return .init()
    }
    if side == .sente { state.senteByoyomi = 0 } else { state.goteByoyomi = 0 }
    let stop = state.outstanding && state.session != .stopping
    endGame(.timeout(loser: side))
    return .init(commands: stop ? [.stop] : [])
  }

  private mutating func endGame(_ result: USIGameResult) {
    state.game = .ended
    state.gameResult = result
    state.gameoverPending = result != .userAbort && hasEnginePlayer
    state.session = state.outstanding ? .stopping : state.session
    state.discardPending = state.outstanding
    state.restartRequest = nil
    state.ponderOffered = false
    state.displayedInfo = false
  }

  private mutating func advanceTurn() {
    resetByoyomi(for: state.side)
    advancePlyWithoutSideChange()
    state.side = opposite(state.side)
    state.displayedInfo = false
  }

  private mutating func advancePlyWithoutSideChange() {
    state.ply += 1
    state.positionId += 1
  }

  private mutating func resetByoyomi(for side: USISide) {
    if side == .sente { state.senteByoyomi = 2 } else { state.goteByoyomi = 2 }
  }

  private func player(at side: USISide) -> USIPlayer {
    side == .sente ? state.sentePlayer : state.gotePlayer
  }

  private var hasEnginePlayer: Bool {
    state.sentePlayer == .engine || state.gotePlayer == .engine
  }

  private func gameoverResult() -> USIGameover? {
    switch state.gameResult {
    case .draw: return .draw
    case .resignation(let loser), .timeout(let loser):
      return opposite(loser) == engineSide ? .win : .lose
    case .checkmate(let winner), .declaredWin(let winner):
      return winner == engineSide ? .win : .lose
    case .none, .engineCrashAbort, .userAbort: return nil
    }
  }

  private var engineSide: USISide? {
    if state.sentePlayer == .engine { return .sente }
    if state.gotePlayer == .engine { return .gote }
    return nil
  }

  private mutating func clearSearch() {
    state.outstanding = false
    state.searchMode = nil
    state.discardPending = false
    activeSearch = nil
    state.displayedInfo = false
  }

  private func command(for request: USISearchRequest) -> USICommand {
    switch request.mode {
    case .normal:
      .go(btime: request.clock.btime, wtime: request.clock.wtime, byoyomi: request.clock.byoyomi)
    case .ponder: .goPonder
    case .analysis: .goInfinite
    }
  }

  private func ignored(_ reason: String) -> USISessionTransition {
    .init(notices: [.diagnostic(reason)])
  }

  private func opposite(_ side: USISide) -> USISide {
    side == .sente ? .gote : .sente
  }
}

extension USISearchRequest {
  fileprivate func modeAllowed(game: USIGameState, playerToMove: USIPlayer, ponderOffered: Bool)
    -> Bool
  {
    switch mode {
    case .normal: game == .playing && playerToMove == .engine
    case .ponder: game == .playing && playerToMove == .human && ponderOffered
    case .analysis: game != .playing
    }
  }
}

extension USIInfo {
  fileprivate func withSentePerspective(sideToMove: USISide) -> USIInfo {
    guard let score else { return self }
    return USIInfo(
      depth: depth,
      selectiveDepth: selectiveDepth,
      multiPV: multiPV,
      score: score.sentePerspective(sideToMove: sideToMove),
      nodes: nodes,
      nodesPerSecond: nodesPerSecond,
      timeMilliseconds: timeMilliseconds,
      hashFull: hashFull,
      principalVariation: principalVariation
    )
  }
}
