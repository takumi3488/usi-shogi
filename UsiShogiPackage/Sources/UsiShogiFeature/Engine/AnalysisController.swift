import Observation
import ShogiCore
import USIEngine

public struct AnalysisEvaluation: Sendable, Equatable {
  public let score: USIScore
  public let depth: Int?

  public init(score: USIScore, depth: Int?) {
    self.score = score
    self.depth = depth
  }
}

@MainActor @Observable
public final class AnalysisController {
  public enum Status: Sendable, Equatable {
    case idle
    case searching
    case stopping
    case disconnected
  }

  public private(set) var candidates: [AnalysisCandidate] = []
  public private(set) var evaluations: [RecordNode.ID: AnalysisEvaluation] = [:]
  public private(set) var status: Status = .idle
  public private(set) var statusMessage = ""
  public private(set) var analyzedNode: RecordNode.ID?
  public private(set) var record = GameRecord()

  private let client: any EngineClient
  private var eventTask: Task<Void, Never>?
  private var currentSearchID: String?
  private var currentSide: USISide = .sente
  private var connectionGeneration = 0
  private var requestGeneration = 0
  private enum Preparation {
    case idle, preparing, applyingOptions, starting, ready, failed
  }

  private let requestedMultiPV: Int?
  private var preparation = Preparation.idle
  private var readyWaiters: [CheckedContinuation<Void, Never>] = []
  private var analyzedNodeIsMainline = false
  public init(client: any EngineClient, multiPV: Int? = nil) {
    self.client = client
    requestedMultiPV = multiPV
    eventTask = Task { [weak self, events = client.events] in
      for await event in events {
        guard let self else { return }
        await self.receive(event)
      }
    }
  }

  public func analyze(record: GameRecord, node: RecordNode.ID) async {
    guard status != .disconnected else { return }
    guard record.nodes.indices.contains(node) else {
      statusMessage = "検討する局面が見つかりません。"
      return
    }
    requestGeneration += 1
    let generation = requestGeneration
    await ensureReady()
    guard preparation == .ready, generation == requestGeneration else { return }

    let oldSearchID = currentSearchID
    self.record = record
    analyzedNodeIsMainline = record.mainline.contains(node)
    analyzedNode = node
    currentSide = record[node].position.sideToMove == .sente ? .sente : .gote
    candidates = []
    let searchID = "analysis-\(connectionGeneration)-\(node)-\(requestGeneration)"
    currentSearchID = searchID
    status = .searching
    statusMessage = "検討中"
    let base: USIPositionBase =
      record.initialPosition.sfen == Position.startpos.sfen
      ? .startPosition : .sfen(record.initialPosition.sfen)
    let moves = record.path(to: node).compactMap { id -> String? in
      guard case .move(let move) = record[id].move else { return nil }
      return move.usi
    }
    let search = EngineSearch(
      searchID: searchID, position: base, moves: moves, mode: .analysis, clock: nil)
    if let oldSearchID { await client.stop(searchID: oldSearchID) }
    guard currentSearchID == searchID, status != .disconnected else { return }
    await client.go(search)
  }
  public func stop() async {
    requestGeneration += 1
    guard let currentSearchID, status == .searching else { return }
    status = .stopping
    statusMessage = "検討を停止中"
    await client.stop(searchID: currentSearchID)
  }

  func close() async {
    await stop()
    eventTask?.cancel()
    completePreparation(.failed)
    await client.quit()
  }

  func resetEvaluations() {
    evaluations.removeAll()
  }

  private func ensureReady() async {
    switch preparation {
    case .idle:
      preparation = .preparing
      await client.prepare()
    case .ready, .failed:
      return
    default:
      break
    }
    await waitUntilReady()
  }

  private func waitUntilReady() async {
    guard preparation != .ready, preparation != .failed else { return }
    await withCheckedContinuation { readyWaiters.append($0) }
  }

  private func completePreparation(_ state: Preparation) {
    preparation = state
    let waiters = readyWaiters
    readyWaiters.removeAll(keepingCapacity: true)
    for waiter in waiters { waiter.resume() }
  }

  /// The candidate's principal variation in Japanese kifu notation, converted move by move
  /// from the analyzed position (▲７六歩・△同　銀 style, with 右・左・上・引・寄・直).
  public func japaneseLine(_ candidate: AnalysisCandidate) -> [String] {
    guard let node = analyzedNode, record.nodes.indices.contains(node) else { return [] }
    // 投了などの特殊ノードでは、直前の実手まで遡って「同」の判定に使う到達地点を取る。
    var previousTo: Square?
    var cursor: RecordNode.ID? = node
    while let id = cursor {
      if case .move(let move) = record[id].move {
        previousTo = move.destination
        break
      }
      cursor = record[id].parent
    }
    return MoveNotation.displayLine(
      pv: candidate.pv, from: record[node].position, previousTo: previousTo)
  }

  @discardableResult
  public func addCandidateVariation(_ candidate: AnalysisCandidate? = nil) -> RecordNode.ID? {
    guard let node = analyzedNode,
      let line = candidate ?? candidates.first,
      !line.pv.isEmpty
    else {
      statusMessage = "追加できる候補手がありません。"
      return nil
    }

    var position = record[node].position
    var moves: [Move] = []
    for text in line.pv {
      guard let move = try? Move(usi: text), position.isLegal(move),
        let next = try? position.applying(move)
      else {
        statusMessage = "候補手順に不正な手があります。"
        return nil
      }
      moves.append(move)
      position = next
    }

    var parent = node
    do {
      for move in moves { parent = try record.append(.move(move), to: parent) }
      statusMessage = "候補手順を変化として追加しました。"
      return parent
    } catch {
      statusMessage = "候補手順を追加できませんでした。"
      return nil
    }
  }

  private func receive(_ event: EngineClientEvent) async {
    switch event {
    case .info(let searchID, let info):
      guard searchID == currentSearchID, status == .searching else { return }
      let score = info.score?.sentePerspective(sideToMove: currentSide)
      let candidate = AnalysisCandidate(
        multipv: info.multiPV ?? 1, score: score, depth: info.depth, nodes: info.nodes,
        pv: info.principalVariation ?? [])
      if let index = candidates.firstIndex(where: { $0.multipv == candidate.multipv }) {
        candidates[index] = candidate
      } else {
        candidates.append(candidate)
      }
      candidates.sort { $0.multipv < $1.multipv }
      if candidate.multipv == 1, let score, let node = analyzedNode, analyzedNodeIsMainline {
        evaluations[node] = AnalysisEvaluation(score: score, depth: info.depth)
      }
    case .bestMove(let searchID, _, _, let stopped):
      guard searchID == currentSearchID else { return }
      currentSearchID = nil
      status = .idle
      statusMessage = stopped ? "検討を停止しました。" : "検討が終了しました。"
    case .searchFailed(let searchID, let message):
      guard searchID == currentSearchID else { return }
      currentSearchID = nil
      status = .idle
      statusMessage = "検討に失敗しました: \(message)"
    case .requestError(_, let message):
      statusMessage = "エンジン要求エラー: \(message)"
      if preparation != .ready { completePreparation(.failed) }
    case .ready(_, _, let options):
      switch preparation {
      case .preparing:
        if let requestedMultiPV,
          let option = options.first(where: { $0.name == "MultiPV" && $0.type == .spin })
        {
          let count = min(
            max(requestedMultiPV, option.minimum ?? 1), option.maximum ?? requestedMultiPV)
          preparation = .applyingOptions
          await client.setOptions(["MultiPV": String(count)])
          return
        }
      case .applyingOptions:
        break
      default:
        return
      }
      preparation = .starting
      await client.newGame()
    case .closed(let reason):
      connectionGeneration += 1
      currentSearchID = nil
      status = .disconnected
      statusMessage = "エンジンに接続できません: \(reason)"
      completePreparation(.failed)
    case .gameStarted:
      guard preparation == .starting else { return }
      completePreparation(.ready)
    }
  }
}
