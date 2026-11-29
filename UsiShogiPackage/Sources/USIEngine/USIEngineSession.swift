import Foundation

public enum USIEngineEvent: Sendable, Equatable {
  case state(USISessionSnapshot)
  case commandSent(String)
  case engineName(String)
  case engineAuthor(String)
  case option(USIOption)
  case info(searchId: Int, positionId: Int, USIInfo)
  case bestMove(searchId: Int, positionId: Int, USIBestMove, ponder: String?, accepted: Bool)
  case diagnostic(String)
  case terminated(Int32)
}

public actor USIEngineSession {
  public nonisolated let events: AsyncStream<USIEngineEvent>
  private let continuation: AsyncStream<USIEngineEvent>.Continuation
  private let transport: any USITransport
  private var core = USISessionCore()
  private var lineReaderTask: Task<Void, Never>?
  private var diagnosticReaderTask: Task<Void, Never>?
  private var terminationReaderTask: Task<Void, Never>?
  private var optionDrafts: [String: USIOptionSetting] = [:]

  public init(transport: any USITransport) {
    let pair = AsyncStream<USIEngineEvent>.makeStream()
    events = pair.stream
    continuation = pair.continuation
    self.transport = transport
  }

  public func start() async {
    if lineReaderTask == nil {
      lineReaderTask = Task { [weak self] in await self?.consumeLines() }
      diagnosticReaderTask = Task { [weak self] in await self?.consumeDiagnostics() }
      terminationReaderTask = Task { [weak self] in await self?.consumeTermination() }
    }
    await apply(core.handle(.start))
  }

  public func setOptionDraft(name: String, setting: USIOptionSetting) {
    optionDrafts[name] = setting
  }

  public func setOptionDrafts(_ settings: [String: USIOptionSetting]) {
    optionDrafts.merge(settings) { _, new in new }
  }

  public func prepare() async {
    let canApplyDrafts =
      (core.state.session == .configuring || core.state.session == .ready)
      && !core.state.outstanding && core.state.game != .playing
    await apply(core.handle(.prepare(options: optionDrafts)))
    if canApplyDrafts { optionDrafts.removeAll(keepingCapacity: true) }
  }

  public func newGame() async { await apply(core.handle(.newGame)) }

  public func startGame(sente: USIPlayer, gote: USIPlayer, first: USISide) async {
    await apply(core.handle(.startGame(sente: sente, gote: gote, first: first)))
  }

  public func humanMove() async { await apply(core.handle(.humanMove)) }

  public func search(_ request: USISearchRequest) async {
    await apply(core.handle(.search(request)))
  }

  public func ponderHit(positionId: Int) async {
    await apply(core.handle(.ponderHit(positionId: positionId)))
  }

  public func ponderMiss(_ request: USISearchRequest) async {
    await apply(core.handle(.ponderMiss(request)))
  }

  public func changeAnalysisPosition(_ request: USISearchRequest) async {
    await apply(core.handle(.analysisPositionChange(request)))
  }

  public func stop() async { await apply(core.handle(.stop)) }

  public func clockTick() async { await apply(core.handle(.clockTick)) }

  public func finishGame(_ result: USIGameResult) async {
    await apply(core.handle(.finishGame(result)))
  }

  public func sendGameover() async { await apply(core.handle(.sendGameover)) }

  public func quit(gracePeriod: Duration = .seconds(2)) async {
    await apply(core.handle(.quit))
    await transport.terminate(after: gracePeriod)
  }

  public func snapshot() -> USISessionSnapshot { core.state }
  public func engineName() -> String? { core.engineName }
  public func engineAuthor() -> String? { core.engineAuthor }
  public func options() -> [USIOption] { core.options.values.sorted { $0.name < $1.name } }

  private func consumeLines() async {
    for await line in transport.lines {
      guard let message = USIProtocol.parse(line) else {
        continuation.yield(.diagnostic("unrecognized engine line: \(line)"))
        continue
      }
      let transition = core.handle(.engineMessage(message))
      await publish(transition)
    }
  }

  private func consumeDiagnostics() async {
    for await text in transport.diagnostics {
      continuation.yield(.diagnostic(text))
    }
  }

  private func consumeTermination() async {
    for await status in transport.termination {
      if let lineReaderTask { await lineReaderTask.value }
      if let diagnosticReaderTask { await diagnosticReaderTask.value }
      let transition = core.handle(.crash)
      await publish(transition)
      continuation.yield(.terminated(status))
    }
  }

  private func apply(_ transition: USISessionTransition) async {
    await publish(transition)
  }

  private func publish(_ transition: USISessionTransition) async {
    for command in transition.commands {
      do {
        try await transport.send(command.line)
        continuation.yield(.commandSent(command.line))
      } catch {
        continuation.yield(.diagnostic("failed to send \(command.line): \(error)"))
        let failure = core.handle(.crash)
        for notice in failure.notices { publish(notice) }
        continuation.yield(.state(core.state))
        return
      }
    }
    for notice in transition.notices { publish(notice) }
    continuation.yield(.state(core.state))
  }

  private func publish(_ notice: USISessionNotice) {
    switch notice {
    case .engineName(let value): continuation.yield(.engineName(value))
    case .engineAuthor(let value): continuation.yield(.engineAuthor(value))
    case .option(let value): continuation.yield(.option(value))
    case .info(let searchId, let positionId, let info):
      continuation.yield(.info(searchId: searchId, positionId: positionId, info))
    case .bestMove(let searchId, let positionId, let move, let ponder, let accepted):
      continuation.yield(
        .bestMove(
          searchId: searchId, positionId: positionId, move, ponder: ponder, accepted: accepted))
    case .diagnostic(let value): continuation.yield(.diagnostic(value))
    }
  }
}
