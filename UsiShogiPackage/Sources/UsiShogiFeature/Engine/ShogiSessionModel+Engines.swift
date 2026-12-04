import Foundation
import ShogiCore
import USIEngine

extension ShogiSessionModel {
  struct AnalysisTarget: Equatable {
    let recordID: UUID
    let nodeID: RecordNode.ID
  }

  var analysisTarget: AnalysisTarget? {
    guard analysisController != nil, !isGameActive else { return nil }
    return AnalysisTarget(recordID: activeRecordID, nodeID: currentNodeID)
  }

  var isGameActive: Bool {
    gameController?.status == .starting || gameController?.status == .playing
  }

  var isAtLivePosition: Bool {
    activeRecordID == liveRecordID && currentNodeID == gameController?.game?.current
  }

  var liveGameNode: RecordNode.ID? { gameController?.game?.current }

  var displayedCandidates: [AnalysisCandidate] {
    guard analyzedRecordID == activeRecordID, let analysisController,
      analysisController.analyzedNode == currentNodeID
    else { return [] }
    return analysisController.candidates
  }

  func startGame(engineSide: ShogiCore.Color?, mainMinutes: Int, byoyomiSeconds: Int) async {
    guard !isStartingEngine, !isGameActive else { return }
    let main = Int64(mainMinutes) * 60_000
    let byoyomi = Int64(byoyomiSeconds) * 1000
    guard main + byoyomi > 0 else {
      engines.startErrorMessage = "持ち時間または秒読みを設定してください。"
      return
    }
    engines.startErrorMessage = nil
    isStartingEngine = true
    defer { isStartingEngine = false }
    await endAnalysis()
    do {
      let client: (any EngineClient)?
      if engineSide == nil {
        client = nil
      } else {
        client = try await engines.makeClient(forAnalysis: false).client
      }
      let controller = GameController(client: client)
      let entry = ShelfRecord(name: "対局", record: GameRecord())
      shelf.insert(entry, at: 0)
      openRecord(entry.id)
      gameController = controller
      liveRecordID = entry.id
      await controller.start(
        engineSide: engineSide,
        timeControl: TimeControl(mainMilliseconds: main, byoyomiMilliseconds: byoyomi))
    } catch {
      engines.startErrorMessage = error.localizedDescription
    }
  }

  func syncLiveRecord() {
    guard let game = gameController?.game, let liveRecordID,
      let index = shelf.firstIndex(where: { $0.id == liveRecordID })
    else { return }
    let previouslyLatest = shelf[index].record?.mainline.last
    shelf[index].record = game.record
    guard activeRecordID == liveRecordID else { return }
    record = game.record
    if currentNodeID == previouslyLatest { selectNode(game.current) }
  }

  func returnToLiveGame() {
    guard let liveRecordID, let game = gameController?.game else { return }
    syncLiveRecord()
    if activeRecordID != liveRecordID { openRecord(liveRecordID) }
    selectNode(game.current)
  }

  func beginAnalysis() async {
    guard !isStartingEngine, !isGameActive, analysisController == nil else { return }
    engines.startErrorMessage = nil
    isStartingEngine = true
    defer { isStartingEngine = false }
    do {
      let connection = try await engines.makeClient(forAnalysis: true)
      analysisController = AnalysisController(
        client: connection.client, multiPV: connection.multiPV)
    } catch {
      engines.startErrorMessage = error.localizedDescription
    }
  }

  func analyze(_ target: AnalysisTarget) async {
    guard target == analysisTarget, let analysisController else { return }
    if analyzedRecordID != target.recordID {
      analysisController.resetEvaluations()
    }
    await analysisController.analyze(record: record, node: target.nodeID)
    if target == analysisTarget, self.analysisController === analysisController {
      analyzedRecordID = target.recordID
    }
  }

  func endAnalysis() async {
    guard let controller = analysisController else { return }
    analysisController = nil
    analyzedRecordID = nil
    await controller.close()
  }

  func addAnalysisVariation(_ candidate: AnalysisCandidate) {
    guard let analysisController, analyzedRecordID == activeRecordID,
      analysisController.analyzedNode == currentNodeID,
      let newNode = analysisController.addCandidateVariation(candidate)
    else { return }
    record = analysisController.record
    if let index = shelf.firstIndex(where: { $0.id == activeRecordID }) {
      shelf[index].record = record
    }
    selectNode(newNode)
  }
}
