#if DEBUG
  import Foundation
  import ShogiCore
  import USIEngine

  /// Deterministic stand-in for the home JSON API, enabled by the `--ui-test-fake-engine`
  /// launch argument so UI tests can drive analysis and engine games without a network.
  /// Analysis reports one line per legal move up to `MultiPV` and runs until stopped;
  /// a game search answers the first legal move after a short think.
  actor UITestEngineClient: EngineClient {
    static let launchArgument = "--ui-test-fake-engine"
    static let profile = (id: "ui-test", name: "テスト用エンジン")

    nonisolated let events: AsyncStream<EngineClientEvent>
    private let continuation: AsyncStream<EngineClientEvent>.Continuation
    private let readyDelay: Duration
    private let thinkDelay: Duration
    private var readyTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var multiPV = 1
    private var activeSearch: (id: String, position: Position)?
    private let refreshAnalysis: Bool

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
      (events, continuation) = AsyncStream.makeStream()
      readyDelay = Self.delay(
        for: "--ui-test-fake-engine-ready-ms", defaultMilliseconds: 0, in: arguments)
      thinkDelay = Self.delay(
        for: "--ui-test-fake-engine-think-ms", defaultMilliseconds: 300, in: arguments)
      refreshAnalysis = arguments.contains("--ui-test-fake-engine-refresh")
    }

    func prepare() async {
      guard readyDelay > .zero else {
        emitReady()
        return
      }
      readyTask?.cancel()
      readyTask = Task {
        do {
          try await Task.sleep(for: readyDelay)
        } catch {
          return
        }
        guard !Task.isCancelled else { return }
        emitReady()
      }
    }

    func setOptions(_ values: [String: String]) async {
      if let value = values["MultiPV"].flatMap(Int.init) { multiPV = value }
      emitReady()
    }

    func newGame() async { continuation.yield(.gameStarted) }

    func go(_ search: EngineSearch) async {
      guard let position = Self.position(for: search) else {
        continuation.yield(.searchFailed(searchID: search.searchID, message: "局面が不正です"))
        return
      }
      activeSearch = (search.searchID, position)
      let moves = position.legalMoves()
      switch search.mode {
      case .analysis:
        for (index, move) in moves.prefix(multiPV).enumerated() {
          // A short principal variation, so tests see more than one ply per candidate.
          var pv = [move.usi]
          var stepped = try? position.applying(move)
          while pv.count < 3, let current = stepped,
            let follow = current.legalMoves().first
          {
            pv.append(follow.usi)
            stepped = try? current.applying(follow)
          }
          continuation.yield(
            .info(
              searchID: search.searchID,
              USIInfo(
                depth: 10, multiPV: index + 1, score: .centipawns(100 - index * 30, bound: .none),
                nodes: 1000, principalVariation: pv)))
        }
        if refreshAnalysis {
          // MultiPV の枠を逆順と正順で交互に再送し続ける。候補の入れ替わりで
          // UI の選択が枠ではなく手に追随することを試験するため。1 回きりの時刻指定だと
          // 遅いテスト環境で展開の操作と前後が入れ替わって不安定になるので、
          // 短い周期で繰り返し、操作の前後どちらでも必ず次の再送が来るようにする。
          let moves = Array(moves.prefix(multiPV))
          let searchID = search.searchID
          searchTask?.cancel()
          searchTask = Task {
            var reversedOrder = true
            while !Task.isCancelled {
              do {
                try await Task.sleep(for: .seconds(2))
              } catch {
                return
              }
              guard activeSearch?.id == searchID else { return }
              let ordered = reversedOrder ? moves.reversed() : moves
              for (index, move) in ordered.enumerated() {
                var pv = [move.usi]
                var stepped = try? position.applying(move)
                while pv.count < 3, let current = stepped,
                  let follow = current.legalMoves().first
                {
                  pv.append(follow.usi)
                  stepped = try? current.applying(follow)
                }
                continuation.yield(
                  .info(
                    searchID: searchID,
                    USIInfo(
                      depth: 12, multiPV: index + 1,
                      score: .centipawns(100 - index * 30, bound: .none),
                      nodes: 2000, principalVariation: pv)))
              }
              reversedOrder.toggle()
            }
          }
        }
      case .normal:
        searchTask?.cancel()
        searchTask = Task {
          do {
            try await Task.sleep(for: thinkDelay)
          } catch {
            return
          }
          guard activeSearch?.id == search.searchID else { return }
          finish(search.searchID, stopped: false)
        }
      case .ponder:
        break
      }
    }

    func stop(searchID: String) async {
      guard activeSearch?.id == searchID else { return }
      finish(searchID, stopped: true)
    }

    func ponderHit(searchID: String) async {}
    func gameover(_ result: USIGameover) async {}

    func quit() async {
      readyTask?.cancel()
      readyTask = nil
      searchTask?.cancel()
      searchTask = nil
      activeSearch = nil
      continuation.finish()
    }

    private func finish(_ searchID: String, stopped: Bool) {
      searchTask?.cancel()
      searchTask = nil
      let move = activeSearch?.position.legalMoves().first
      activeSearch = nil
      continuation.yield(
        .bestMove(
          searchID: searchID, move.map { .move($0.usi) } ?? .resign, ponder: nil,
          stopped: stopped))
    }

    private func emitReady() {
      continuation.yield(
        .ready(
          name: Self.profile.name, author: "UI test",
          options: [
            USIOption(name: "MultiPV", type: .spin, defaultValue: "1", minimum: 1, maximum: 5),
            USIOption(name: "USI_Ponder", type: .check, defaultValue: "false"),
          ]))
    }
    private static func delay(
      for argument: String, defaultMilliseconds: Int, in arguments: [String]
    ) -> Duration {
      guard let index = arguments.firstIndex(of: argument),
        arguments.indices.contains(index + 1),
        let milliseconds = Int(arguments[index + 1])
      else { return .milliseconds(defaultMilliseconds) }
      return .milliseconds(max(0, milliseconds))
    }

    private static func position(for search: EngineSearch) -> Position? {
      var position: Position
      switch search.position {
      case .startPosition: position = .startpos
      case .sfen(let sfen):
        guard let parsed = try? Position(sfen: sfen) else { return nil }
        position = parsed
      }
      for text in search.moves {
        guard let move = try? Move(usi: text), let next = try? position.applying(move) else {
          return nil
        }
        position = next
      }
      return position
    }
  }
#endif
