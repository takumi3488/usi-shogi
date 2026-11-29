import Foundation

public actor RemoteEngineClient: EngineClient {
  public nonisolated let events: AsyncStream<EngineClientEvent>
  public nonisolated let diagnostics: AsyncStream<String>

  private let connection: any WebSocketConnection
  private let eventContinuation: AsyncStream<EngineClientEvent>.Continuation
  private let diagnosticContinuation: AsyncStream<String>.Continuation
  private let pingIntervalNanoseconds: UInt64
  private var readerTask: Task<Void, Never>?
  private var pingTask: Task<Void, Never>?
  private var sendTail: Task<String?, Never>?
  private var sessionID: String?
  private var isClosed = false

  public init(
    connection: any WebSocketConnection,
    pingIntervalNanoseconds: UInt64 = 10_000_000_000
  ) {
    let eventStream = AsyncStream<EngineClientEvent>.makeStream()
    let diagnosticStream = AsyncStream<String>.makeStream()
    self.events = eventStream.stream
    self.diagnostics = diagnosticStream.stream
    self.eventContinuation = eventStream.continuation
    self.diagnosticContinuation = diagnosticStream.continuation
    self.connection = connection
    self.pingIntervalNanoseconds = pingIntervalNanoseconds
    self.readerTask = nil
    self.pingTask = nil
    self.sendTail = nil
    self.sessionID = nil
    self.isClosed = false

    Task { [weak self] in await self?.start() }
  }

  private func start() {
    readerTask = Task { [weak self] in await self?.readFrames() }
    pingTask = Task { [weak self] in await self?.keepAlive() }
  }

  public static func connect(profile: RemoteEngineProfile, token: String) throws
    -> RemoteEngineClient
  {
    let url = try RemoteEndpoint.websocketURL(profile: profile)
    return RemoteEngineClient(connection: URLSessionWebSocketConnection(url: url, token: token))
  }

  public func prepare() async {
    await sendFrame(["type": "prepare"])
  }

  public func setOptions(_ values: [String: String]) async {
    await sendFrame(["type": "setOptions", "options": values])
  }

  public func newGame() async {
    await sendFrame(["type": "newGame"])
  }

  public func go(_ search: EngineSearch) async {
    var frame: [String: Any] = [
      "type": "go",
      "searchID": search.searchID,
      "position": Self.jsonPosition(search.position),
      "moves": search.moves,
      "mode": search.mode.rawValue,
    ]
    if let clock = search.clock {
      frame["clock"] = [
        "btime": clock.btime,
        "wtime": clock.wtime,
        "byoyomi": clock.byoyomi,
      ]
    }
    await sendFrame(frame)
  }

  public func stop(searchID: String) async {
    await sendFrame(["type": "stop", "searchID": searchID])
  }

  public func ponderHit(searchID: String) async {
    await sendFrame(["type": "ponderhit", "searchID": searchID])
  }

  public func gameover(_ result: USIGameover) async {
    await sendFrame(["type": "gameover", "result": result.rawValue])
  }

  public func quit() async {
    guard !isClosed else { return }
    await sendFrame(["type": "quit"])
    await close(reason: "リモートエンジンとの接続を終了しました。")
  }

  private func readFrames() async {
    while !Task.isCancelled && !isClosed {
      do {
        await consume(try await connection.receiveText())
      } catch {
        await close(reason: "リモートエンジンとの接続が切断されました。")
      }
    }
  }

  private func keepAlive() async {
    while !Task.isCancelled && !isClosed {
      try? await Task.sleep(nanoseconds: pingIntervalNanoseconds)
      guard !Task.isCancelled && !isClosed else { return }
      do {
        try await connection.ping()
      } catch {
        await close(reason: "リモートエンジンとの接続が切断されました。")
      }
    }
  }

  private func sendFrame(_ frame: [String: Any]) async {
    guard !isClosed else { return }
    guard
      JSONSerialization.isValidJSONObject(frame),
      let data = try? JSONSerialization.data(withJSONObject: frame, options: [.sortedKeys]),
      let text = String(data: data, encoding: .utf8)
    else {
      diagnose("送信フレームをJSONに変換できませんでした。")
      return
    }

    let previous = sendTail
    let connection = self.connection
    let task = Task<String?, Never> {
      if let previous, let error = await previous.value { return error }
      do {
        try await connection.send(text: text)
        return nil
      } catch {
        return "send failed"
      }
    }
    sendTail = task
    if await task.value != nil {
      await close(reason: "リモートエンジンとの接続が切断されました。")
    }
  }

  private func consume(_ text: String) async {
    guard let data = text.data(using: .utf8),
      let frame = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let type = frame["type"] as? String,
      let receivedSessionID = frame["sessionID"] as? String
    else {
      diagnose("不正なJSONフレームを受信しました。")
      return
    }

    if type == "hello" {
      guard sessionID == nil else {
        diagnose("重複したhelloフレームを無視しました。")
        return
      }
      sessionID = receivedSessionID
      return
    }
    guard let sessionID else {
      diagnose("helloより前のフレームを無視しました。")
      return
    }
    guard receivedSessionID == sessionID else {
      diagnose("別の接続世代のフレームを無視しました。")
      return
    }

    switch type {
    case "ready":
      guard let engine = frame["engine"] as? [String: Any] else {
        diagnose("readyフレームにengine情報がありません。")
        return
      }
      let options = (frame["options"] as? [[String: Any]] ?? []).compactMap(Self.decodeOption)
      eventContinuation.yield(
        .ready(
          name: engine["name"] as? String ?? "",
          author: engine["author"] as? String ?? "",
          options: options
        ))
    case "gameStarted":
      eventContinuation.yield(.gameStarted)
    case "searchStarted":
      break
    case "info":
      guard let searchID = frame["searchID"] as? String else {
        diagnose("infoフレームにsearchIDがありません。")
        return
      }
      eventContinuation.yield(.info(searchID: searchID, Self.decodeInfo(frame)))
    case "bestmove":
      guard let searchID = frame["searchID"] as? String,
        let moveText = frame["move"] as? String,
        let stopped = frame["stopped"] as? Bool
      else {
        diagnose("bestmoveフレームの形式が不正です。")
        return
      }
      let move: USIBestMove
      switch moveText {
      case "resign": move = .resign
      case "win": move = .win
      default: move = .move(moveText)
      }
      eventContinuation.yield(
        .bestMove(searchID: searchID, move, ponder: frame["ponder"] as? String, stopped: stopped))
    case "error":
      guard let code = frame["code"] as? String, let message = frame["message"] as? String else {
        diagnose("errorフレームの形式が不正です。")
        return
      }
      let searchID = frame["searchID"] as? String
      if let searchID {
        eventContinuation.yield(.searchFailed(searchID: searchID, message: message))
      }
      if ["protocol", "engineExited", "leaseExpired"].contains(code) {
        await close(reason: message)
      } else if searchID == nil {
        eventContinuation.yield(.requestError(code: code, message: message))
      }
    default:
      diagnose("未知のサーバーフレームを受信しました: \(type)")
    }
  }

  private func close(reason: String) async {
    guard !isClosed else { return }
    isClosed = true
    readerTask?.cancel()
    pingTask?.cancel()
    eventContinuation.yield(.closed(reason: reason))
    eventContinuation.finish()
    diagnosticContinuation.finish()
    await connection.close()
  }

  private func diagnose(_ message: String) {
    diagnosticContinuation.yield(message)
  }

  private static func jsonPosition(_ position: USIPositionBase) -> Any {
    switch position {
    case .startPosition: "startpos"
    case .sfen(let sfen): ["sfen": sfen]
    }
  }

  private static func decodeOption(_ value: [String: Any]) -> USIOption? {
    guard let name = value["name"] as? String, let kind = value["kind"] as? String,
      let type = USIOptionType(rawValue: kind)
    else { return nil }
    return USIOption(
      name: name,
      type: type,
      defaultValue: value["default"] as? String,
      minimum: value["min"] as? Int,
      maximum: value["max"] as? Int,
      variables: value["choices"] as? [String] ?? []
    )
  }

  private static func decodeInfo(_ frame: [String: Any]) -> USIInfo {
    USIInfo(
      depth: frame["depth"] as? Int,
      selectiveDepth: frame["seldepth"] as? Int,
      multiPV: frame["multipv"] as? Int,
      score: decodeScore(frame["score"] as? [String: Any]),
      nodes: int64(frame["nodes"]),
      nodesPerSecond: int64(frame["nps"]),
      timeMilliseconds: int64(frame["timeMs"]),
      hashFull: frame["hashfull"] as? Int,
      principalVariation: frame["pv"] as? [String]
    )
  }

  private static func decodeScore(_ value: [String: Any]?) -> USIScore? {
    guard let value else { return nil }
    let bound: USIScoreBound
    switch value["bound"] as? String {
    case "lower": bound = .lower
    case "upper": bound = .upper
    default: bound = .none
    }
    if let cp = value["cp"] as? Int { return .centipawns(cp, bound: bound) }
    if let mate = value["mate"] as? Int { return .mate(mate, bound: bound) }
    return nil
  }

  private static func int64(_ value: Any?) -> Int64? {
    guard let number = value as? NSNumber else { return nil }
    return number.int64Value
  }
}
