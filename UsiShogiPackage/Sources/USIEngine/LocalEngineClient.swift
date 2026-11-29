import Foundation

public actor LocalEngineClient: EngineClient {
  private struct ActiveSearch: Sendable {
    let search: EngineSearch
    let coreID: Int
    let positionID: Int
    let sideToMove: USISide
    var stopRequested: Bool
  }

  public nonisolated let events: AsyncStream<EngineClientEvent>
  private let continuation: AsyncStream<EngineClientEvent>.Continuation
  private let session: USIEngineSession
  private var reader: Task<Void, Never>?
  private var active: ActiveSearch?
  private var queued: EngineSearch?
  private var startingSearchID: String?
  private var startingSearchMode: EngineSearchMode?
  private var pendingAbortSearchID: String?
  private var pendingStopSearchID: String?
  private var options: [String: String] = [:]
  private var engineName = ""
  private var engineAuthor = ""
  private var engineSide: USISide?
  private var awaitingReady = false
  private var readyWaiters: [CheckedContinuation<Void, Never>] = []
  private var pendingGameover = false
  private var closed = false

  public init(transport: any USITransport) {
    let pair = AsyncStream<EngineClientEvent>.makeStream()
    events = pair.stream
    continuation = pair.continuation
    session = USIEngineSession(transport: transport)
  }

  #if os(macOS)
    public static func launch(
      executableURL: URL, currentDirectoryURL: URL, arguments: [String] = []
    ) throws -> LocalEngineClient {
      LocalEngineClient(
        transport: try ProcessTransport(
          executableURL: executableURL, currentDirectoryURL: currentDirectoryURL,
          arguments: arguments))
    }
  #endif

  public func prepare() async {
    guard !closed else { return }
    startReaderIfNeeded()
    let state = await session.snapshot()
    if state.session == .ready, state.readyAcknowledged {
      emit(.ready(name: engineName, author: engineAuthor, options: await session.options()))
    } else if state.session == .ready {
      await ensureReady()
    } else {
      await session.start()
    }
  }

  public func setOptions(_ values: [String: String]) async {
    guard !closed else { return }
    options.merge(values) { _, new in new }
    guard active == nil, queued == nil, startingSearchID == nil else { return }
    let state = await session.snapshot()
    guard state.session == .ready || state.session == .configuring || state.session == .notStarted,
      state.game != .playing
    else { return }
    await applyOptions()
  }

  public func newGame() async {
    guard !closed else { return }
    let state = await session.snapshot()
    guard state.session == .ready, !state.outstanding, state.game != .playing,
      startingSearchID == nil
    else {
      emit(.requestError(code: "not_ready", message: "new game requires an idle ready engine"))
      return
    }
    await ensureReady()
    await session.newGame()
    guard (await session.snapshot()).prepared else {
      emit(.requestError(code: "not_ready", message: "engine is not prepared"))
      return
    }
    emit(.gameStarted)
  }

  public func go(_ search: EngineSearch) async {
    guard !closed else {
      emit(.requestError(code: "closed", message: "engine connection is closed"))
      return
    }
    guard !pendingGameover else {
      emit(.requestError(code: "game_ended", message: "the engine game has ended"))
      return
    }
    if active != nil || startingSearchID != nil {
      if let queued { emit(.searchFailed(searchID: queued.searchID, message: "superseded")) }
      queued = search
      if active != nil {
        await requestStop()
      } else {
        pendingStopSearchID = startingSearchID
      }
      return
    }
    await start(search)
  }

  public func stop(searchID: String) async {
    guard var active, active.search.searchID == searchID else {
      if startingSearchID == searchID {
        pendingStopSearchID = searchID
        if startingSearchMode != .analysis { pendingAbortSearchID = searchID }
      }
      return
    }
    let state = await session.snapshot()
    if active.search.mode != .analysis, state.game == .playing {
      active.stopRequested = true
      self.active = active
      await session.finishGame(.userAbort)
    } else {
      await requestStop()
    }
  }

  public func ponderHit(searchID: String) async {
    guard let active, active.search.searchID == searchID, active.search.mode == .ponder else {
      emit(.requestError(code: "invalid_search", message: "no matching ponder search"))
      return
    }
    await session.ponderHit(positionId: active.positionID)
  }

  public func gameover(_ result: USIGameover) async {
    guard !closed else { return }
    let state = await session.snapshot()
    if state.game == .playing, let engineSide {
      let outcome: USIGameResult
      switch result {
      case .win: outcome = .checkmate(winner: engineSide)
      case .lose: outcome = .resignation(loser: engineSide)
      case .draw: outcome = .draw
      }
      if let queued { emit(.searchFailed(searchID: queued.searchID, message: "game ended")) }
      queued = nil
      if var active {
        active.stopRequested = true
        self.active = active
      }
      pendingGameover = true
      await session.finishGame(outcome)
    }
    if !(await session.snapshot()).outstanding {
      await session.sendGameover()
      pendingGameover = false
    }
  }

  public func quit() async {
    guard !closed else { return }
    failOutstanding("engine closed")
    resumeReadyWaiters()
    closed = true
    await session.quit()
    emit(.closed(reason: "engine quit"))
    continuation.finish()
  }

  private func startReaderIfNeeded() {
    guard reader == nil else { return }
    let events = session.events
    reader = Task { [weak self] in
      for await event in events {
        guard let self else { return }
        await self.consume(event)
      }
    }
  }

  private func consume(_ event: USIEngineEvent) async {
    guard !closed else { return }
    switch event {
    case .state(let state):
      if state.session == .configuring {
        await applyOptions()
      } else if state.session == .ready {
        if awaitingReady {
          awaitingReady = false
          emit(.ready(name: engineName, author: engineAuthor, options: await session.options()))
        }
        let waiters = readyWaiters
        readyWaiters.removeAll(keepingCapacity: true)
        for waiter in waiters { waiter.resume() }
      } else if state.session == .crashed {
        let waiters = readyWaiters
        readyWaiters.removeAll(keepingCapacity: true)
        for waiter in waiters { waiter.resume() }
        close(reason: "engine process terminated")
      }
    case .engineName(let value): engineName = value
    case .engineAuthor(let value): engineAuthor = value
    case .option: break
    case .info(let coreID, _, let info):
      guard let active, active.coreID == coreID else { return }
      emit(
        .info(
          searchID: active.search.searchID, localPerspective(info, sideToMove: active.sideToMove)))
    case .bestMove(let coreID, _, let move, let ponder, _):
      guard let resolved = active, resolved.coreID == coreID else { return }
      if pendingStopSearchID == resolved.search.searchID { pendingStopSearchID = nil }
      active = nil
      emit(
        .bestMove(
          searchID: resolved.search.searchID, move, ponder: ponder,
          stopped: resolved.stopRequested))
      if let next = queued {
        queued = nil
        await start(next)
      } else if pendingGameover {
        await session.sendGameover()
        pendingGameover = false
      } else if !options.isEmpty, !(await session.snapshot()).gameoverPending {
        await applyOptions()
      }
    case .diagnostic: break
    case .terminated:
      close(reason: "engine process terminated")
    case .commandSent: break
    }
  }

  private func start(_ search: EngineSearch) async {
    startingSearchID = search.searchID
    startingSearchMode = search.mode
    defer {
      if startingSearchID == search.searchID {
        startingSearchID = nil
        startingSearchMode = nil
      }
    }
    let state = await session.snapshot()
    guard state.session == .ready, !state.outstanding else {
      emit(.requestError(code: "not_ready", message: "engine is not ready for a search"))
      return
    }

    let side = sideToMove(search)
    var positionID = state.positionId
    switch search.mode {
    case .analysis:
      guard state.game != .playing else {
        emit(.requestError(code: "game_active", message: "analysis is unavailable during a game"))
        return
      }
      if !state.prepared {
        await ensureReady()
        await session.newGame()
      }
    case .normal:
      if state.game == .setup {
        engineSide = side
        let sente: USIPlayer = side == .sente ? .engine : .human
        let gote: USIPlayer = side == .gote ? .engine : .human
        await session.startGame(sente: sente, gote: gote, first: side)
      } else if state.side != side {
        if player(state.side, in: state) == .human, side == opposite(state.side) {
          await session.humanMove()
          positionID += 1
        } else {
          emit(.requestError(code: "position_mismatch", message: "search side does not match game"))
          return
        }
      }
    case .ponder:
      positionID += 1
    }

    guard !closed else { return }
    let coreID = (await session.snapshot()).searchId + 1
    let mode: USISearchMode =
      switch search.mode {
      case .normal: .normal
      case .ponder: .ponder
      case .analysis: .analysis
      }
    let request = USISearchRequest(
      mode: mode,
      position: USIPosition(base: search.position, moves: search.moves),
      positionId: positionID,
      sideToMove: side,
      clock: search.clock ?? .init(btime: 0, wtime: 0, byoyomi: 0))
    active = ActiveSearch(
      search: search, coreID: coreID, positionID: positionID, sideToMove: side,
      stopRequested: false)
    startingSearchID = nil
    startingSearchMode = nil
    await session.search(request)
    if pendingAbortSearchID == search.searchID {
      pendingAbortSearchID = nil
      pendingStopSearchID = nil
      if var active {
        active.stopRequested = true
        self.active = active
      }
      await session.finishGame(.userAbort)
    } else if pendingStopSearchID == search.searchID || queued != nil {
      pendingStopSearchID = nil
      await requestStop()
    }
    let started = await session.snapshot()
    guard let active, active.search.searchID == search.searchID, active.coreID == coreID else {
      return
    }
    guard started.searchId == coreID else {
      self.active = nil
      emit(.searchFailed(searchID: search.searchID, message: "engine refused the search"))
      if let next = queued {
        queued = nil
        await start(next)
      }
      return
    }
  }
  private func requestStop() async {
    guard var active, !active.stopRequested else { return }
    active.stopRequested = true
    self.active = active
    await session.stop()
  }

  private func applyOptions() async {
    guard active == nil, queued == nil else { return }
    let state = await session.snapshot()
    guard state.session == .configuring || state.session == .ready,
      state.game != .playing, !state.outstanding,
      state.session == .configuring || !options.isEmpty
    else { return }
    if !options.isEmpty {
      await session.setOptionDrafts(options.mapValues(USIOptionSetting.value))
      options.removeAll(keepingCapacity: true)
    }
    awaitingReady = true
    await session.prepare()
  }

  private func close(reason: String) {
    guard !closed else { return }
    failOutstanding(reason)
    resumeReadyWaiters()
    closed = true
    emit(.closed(reason: reason))
    continuation.finish()
  }

  private func failOutstanding(_ message: String) {
    if let active { emit(.searchFailed(searchID: active.search.searchID, message: message)) }
    if let queued { emit(.searchFailed(searchID: queued.searchID, message: message)) }
    active = nil
    queued = nil
    startingSearchID = nil
    startingSearchMode = nil
    pendingStopSearchID = nil
    pendingAbortSearchID = nil
  }
  private func resumeReadyWaiters() {
    let waiters = readyWaiters
    readyWaiters.removeAll(keepingCapacity: true)
    for waiter in waiters { waiter.resume() }
  }

  private func waitUntilReady() async {
    await withCheckedContinuation { continuation in readyWaiters.append(continuation) }
  }
  private func ensureReady() async {
    guard !(await session.snapshot()).readyAcknowledged else { return }
    awaitingReady = true
    let ready = Task { await self.waitUntilReady() }
    if !options.isEmpty {
      await session.setOptionDrafts(options.mapValues(USIOptionSetting.value))
      options.removeAll(keepingCapacity: true)
    }
    await session.prepare()
    await ready.value
  }

  private func emit(_ event: EngineClientEvent) {
    continuation.yield(event)
  }

  private func sideToMove(_ search: EngineSearch) -> USISide {
    let initial: USISide
    switch search.position {
    case .startPosition: initial = .sente
    case .sfen(let sfen):
      initial = sfen.split(whereSeparator: \.isWhitespace).dropFirst().first == "w" ? .gote : .sente
    }
    return search.moves.count.isMultiple(of: 2) ? initial : opposite(initial)
  }

  private func opposite(_ side: USISide) -> USISide { side == .sente ? .gote : .sente }

  private func player(_ side: USISide, in state: USISessionSnapshot) -> USIPlayer {
    side == .sente ? state.sentePlayer : state.gotePlayer
  }

  private func localPerspective(_ info: USIInfo, sideToMove: USISide) -> USIInfo {
    guard let score = info.score else { return info }
    return USIInfo(
      depth: info.depth, selectiveDepth: info.selectiveDepth, multiPV: info.multiPV,
      score: score.sentePerspective(sideToMove: sideToMove), nodes: info.nodes,
      nodesPerSecond: info.nodesPerSecond, timeMilliseconds: info.timeMilliseconds,
      hashFull: info.hashFull, principalVariation: info.principalVariation)
  }
}
