import Foundation
import Observation
import ShogiCore

public enum BoardSelection: Equatable {
  case square(Square)
  case hand(PieceKind)
}

public struct PromotionChoice: Equatable {
  public let from: Square
  public let to: Square

  public init(from: Square, to: Square) {
    self.from = from
    self.to = to
  }
}

public struct ShelfRecord: Identifiable {
  public let id: UUID
  public var name: String
  public var fileURL: URL?
  public var record: GameRecord?
  public var errorMessage: String?

  public init(
    id: UUID = UUID(), name: String, fileURL: URL? = nil, record: GameRecord? = nil,
    errorMessage: String? = nil
  ) {
    self.id = id
    self.name = name
    self.fileURL = fileURL
    self.record = record
    self.errorMessage = errorMessage
  }
}

public enum AnnotationKind: String, Codable, Sendable {
  case square
  case arrow
}

public struct BoardAnnotation: Identifiable, Codable, Hashable, Sendable {
  public let id: UUID
  public let kind: AnnotationKind
  public let from: String
  public let to: String?

  public init(id: UUID = UUID(), kind: AnnotationKind, from: String, to: String? = nil) {
    self.id = id
    self.kind = kind
    self.from = from
    self.to = to
  }
}

@MainActor
@Observable
public final class ShogiSessionModel {
  public var shelf: [ShelfRecord]
  public var activeRecordID: UUID
  public var record: GameRecord
  public var currentNodeID = GameRecord.rootID
  public var selection: BoardSelection?
  public var pendingPromotion: PromotionChoice?
  public var cursorSquare = Square(file: 7, rank: 7)
  public var isFlipped = false
  public var annotationMode = false
  private var annotationsByNode: [String: [BoardAnnotation]] = [:]
  public var statusText: String?
  public var isImporterPresented = false
  public var isSettingsPresented = false
  public var pastedPositionText = ""

  let engines = WorkspaceEngines()
  var gameController: GameController?
  var liveRecordID: UUID?
  var analysisController: AnalysisController?
  var analyzedRecordID: UUID?
  var isStartingEngine = false

  private let recordsDirectory: URL
  private var activeRecordFileURL: URL?
  private let defaults: UserDefaults
  private let pieceSound: any PieceSoundPlaying

  public convenience init(
    recordsDirectory: URL? = nil, launchArguments: [String] = ProcessInfo.processInfo.arguments
  ) {
    self.init(
      recordsDirectory: recordsDirectory, launchArguments: launchArguments, defaults: .standard,
      pieceSound: PieceSoundPlayer())
  }

  init(
    recordsDirectory: URL?, launchArguments: [String], defaults: UserDefaults,
    pieceSound: any PieceSoundPlaying
  ) {
    self.defaults = defaults
    self.pieceSound = pieceSound
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
      .first
    self.recordsDirectory =
      recordsDirectory ?? support?.appendingPathComponent("Records", isDirectory: true)
      ?? FileManager.default.temporaryDirectory.appendingPathComponent(
        "UsiShogiRecords", isDirectory: true)

    let initialRecord = GameRecord()
    let initial = ShelfRecord(name: "新しい棋譜", record: initialRecord)
    self.shelf = [initial]
    self.activeRecordID = initial.id
    self.record = initialRecord
    try? FileManager.default.createDirectory(
      at: self.recordsDirectory, withIntermediateDirectories: true)
    loadSavedRecords()

    if launchArguments.contains("--ui-test-promotion") {
      loadPromotionFixture()
    } else if launchArguments.contains("--ui-test-illegal") {
      loadIllegalFixture()
    } else if launchArguments.contains("--ui-test-annotation") {
      annotationMode = true
    }
    if launchArguments.contains("--simless-midgame") {
      loadMidgameFixture()
    } else if launchArguments.contains("--simless-promotion") {
      loadPromotionFixture()
      selectSquare(Square(file: 5, rank: 3))
      selectSquare(Square(file: 5, rank: 2))
    } else if launchArguments.contains("--simless-illegal") {
      loadIllegalFixture()
      selectSquare(Square(file: 7, rank: 7))
      selectSquare(Square(file: 7, rank: 5))
    } else if launchArguments.contains("--simless-variations") {
      loadVariationFixture()
    } else if launchArguments.contains("--simless-error-shelf") {
      loadErrorShelfFixture()
    } else if launchArguments.contains("--simless-annotation") {
      loadAnnotationFixture()
    }
    #if DEBUG
      if launchArguments.contains("--simless-analysis") {
        // simless の render で検討パネルを出すフィクスチャ: 偽エンジンで即座に候補を返す。
        let controller = AnalysisController(client: UITestEngineClient(), multiPV: 3)
        analysisController = controller
        analyzedRecordID = activeRecordID
        let initialRecord = record
        let node = currentNodeID
        Task { await controller.analyze(record: initialRecord, node: node) }
      }
      if launchArguments.contains("--simless-live-game") {
        // simless の render で対局操作バーを出すフィクスチャ: 人間同士の対局を即座に始める。
        Task { await self.startGame(engineSide: nil, mainMinutes: 5, byoyomiSeconds: 10) }
      }
    #endif
  }

  private func loadSavedRecords() {
    guard
      let urls = try? FileManager.default.contentsOfDirectory(
        at: recordsDirectory, includingPropertiesForKeys: nil
      ).sorted(by: {
        $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
      })
    else { return }
    for url in urls where ["kif", "kifu", "csa", "usi"].contains(url.pathExtension.lowercased()) {
      do {
        let data = try Data(contentsOf: url)
        let parsed = try RecordText.parse(data)
        let entry = ShelfRecord(name: url.lastPathComponent, fileURL: url, record: parsed)
        shelf.insert(entry, at: 0)
      } catch let error as RecordParseError {
        shelf.insert(
          ShelfRecord(name: url.lastPathComponent, fileURL: url, errorMessage: error.message),
          at: 0)
      } catch {
        shelf.insert(
          ShelfRecord(
            name: url.lastPathComponent,
            fileURL: url,
            errorMessage: "読み込みに失敗しました: \(error.localizedDescription)"),
          at: 0)
      }
    }
  }

  public var currentPosition: Position { record[currentNodeID].position }

  private static let preparingNotice = "エンジンの準備ができるまでお待ちください"
  private static let engineTurnNotice = "エンジンの手番です"

  private var gameInputBlockingMessage: String? {
    guard activeRecordID == liveRecordID, let controller = gameController else { return nil }
    if controller.status == .starting { return Self.preparingNotice }
    guard controller.status == .playing, let game = controller.game,
      game.player(game.sideToMove) == .engine
    else { return nil }
    return Self.engineTurnNotice
  }

  var isGameInputBlocked: Bool { gameInputBlockingMessage != nil }

  /// Drops a "please wait" notice once the human may move again, so it does not linger.
  func clearInputBlockingNotice() {
    guard let statusText, [Self.preparingNotice, Self.engineTurnNotice].contains(statusText)
    else { return }
    self.statusText = nil
  }

  public var lastMoveSquares: Set<Square> {
    guard let move = record[currentNodeID].move else { return [] }
    if case .move(let move) = move {
      switch move {
      case .normal(let from, let to, _): return [from, to]
      case .drop(_, let to): return [to]
      }
    }
    return []
  }

  public var selectedDestinations: [Square] {
    switch selection {
    case .square(let square): currentPosition.legalDestinations(from: square)
    case .hand(let kind): currentPosition.legalDestinations(forHand: kind)
    case nil: []
    }
  }

  public var currentAnnotations: [BoardAnnotation] {
    annotationsByNode[annotationKey(for: currentNodeID), default: []]
  }

  public var activeRecordName: String {
    shelf.first(where: { $0.id == activeRecordID })?.name ?? "棋譜"
  }

  public func openRecord(_ id: UUID) {
    guard let entry = shelf.first(where: { $0.id == id }) else { return }
    guard let record = entry.record else {
      statusText = "\(entry.name): \(entry.errorMessage ?? "棋譜を開けません")"
      return
    }
    activeRecordID = id
    self.record = record
    activeRecordFileURL = entry.fileURL
    currentNodeID = GameRecord.rootID
    selection = nil
    pendingPromotion = nil
    isFlipped = false
    annotationsByNode = [:]
    statusText = nil
    loadAnnotations()
  }

  public func openBundledSample() {
    var sample = GameRecord()
    var parent = GameRecord.rootID
    do {
      for usi in ["7g7f", "3c3d", "2g2f", "8c8d", "2f2e"] {
        let move = try Move(usi: usi)
        let id = try sample.append(.move(move), to: parent)
        if usi == "2g2f" { sample.setComment("歩を進めました。", at: id) }
        parent = id
      }
      let entry = ShelfRecord(name: "サンプル棋譜.kifu", record: sample)
      shelf.insert(entry, at: 0)
      openRecord(entry.id)
      currentNodeID = parent
    } catch {
      statusText = "サンプル棋譜を読み込めません: \(error)"
    }
  }

  public func createNewRecord() {
    let entry = ShelfRecord(name: "新しい棋譜", record: GameRecord())
    shelf.insert(entry, at: 0)
    openRecord(entry.id)
  }

  public func openURLs(_ urls: [URL]) {
    for url in urls {
      let hasScope = url.startAccessingSecurityScopedResource()
      defer { if hasScope { url.stopAccessingSecurityScopedResource() } }
      do {
        let data = try Data(contentsOf: url)
        var parsedRecord: GameRecord?
        var parseError: String?
        do {
          parsedRecord = try RecordText.parse(data)
        } catch let error as RecordParseError {
          parseError = error.message
        } catch {
          parseError = error.localizedDescription
        }
        let storedURL = copyIntoShelf(url, data: data)
        let storageError = storedURL == nil ? "棋譜を棚に保存できませんでした" : nil
        let errors = [parseError, storageError].compactMap { $0 }
        let entry = ShelfRecord(
          name: storedURL?.lastPathComponent ?? url.lastPathComponent, fileURL: storedURL,
          record: parsedRecord, errorMessage: errors.isEmpty ? nil : errors.joined(separator: "／"))
        shelf.insert(entry, at: 0)
        if parsedRecord != nil {
          openRecord(entry.id)
          if let storageError { statusText = "\(url.lastPathComponent): \(storageError)" }
        } else {
          statusText = "\(entry.name): \(errors.joined(separator: "／"))"
        }
      } catch {
        let entry = ShelfRecord(
          name: url.lastPathComponent, errorMessage: "読み込みに失敗しました: \(error.localizedDescription)")
        shelf.insert(entry, at: 0)
        statusText = "\(entry.name): \(entry.errorMessage ?? "読み込めません")"
      }
    }
  }

  public func openURL(_ url: URL) {
    guard url.isFileURL else {
      statusText = "ファイル URL ではありません"
      return
    }
    openURLs([url])
  }

  public func selectSquare(_ square: Square) {
    cursorSquare = square
    if annotationMode {
      addAnnotation(.init(kind: .square, from: square.usi))
      return
    }
    if let message = gameInputBlockingMessage {
      statusText = message
      return
    }
    if pendingPromotion != nil {
      pendingPromotion = nil
      selection = nil
    }
    if let piece = currentPosition.piece(at: square), piece.color == currentPosition.sideToMove {
      if case .square(let source) = selection, source == square {
        selection = nil
      } else {
        selection = .square(square)
        pendingPromotion = nil
        statusText = nil
      }
      return
    }
    guard let selection else { return }
    switch selection {
    case .square(let from): attemptMove(from: from, to: square)
    case .hand(let kind): attemptDrop(kind: kind, to: square)
    }
  }

  public func selectHandPiece(_ kind: PieceKind) {
    if let message = gameInputBlockingMessage {
      statusText = message
      return
    }
    guard kind.isHandPiece else { return }
    guard currentPosition.hand(for: currentPosition.sideToMove).count(of: kind) > 0 else {
      statusText = moveErrorText(.noPieceInHand)
      return
    }
    selection = .hand(kind)
    pendingPromotion = nil
    statusText = nil
  }

  public func choosePromotion(_ promote: Bool) {
    guard let choice = pendingPromotion else { return }
    pendingPromotion = nil
    submit(.normal(from: choice.from, to: choice.to, promote: promote))
  }

  public func cancelSelection() {
    selection = nil
    pendingPromotion = nil
    statusText = nil
  }

  public func moveCursor(fileBy fileDelta: Int, rankBy rankDelta: Int) {
    let file = min(9, max(1, cursorSquare.file + fileDelta))
    let rank = min(9, max(1, cursorSquare.rank + rankDelta))
    cursorSquare = Square(file: file, rank: rank)
  }

  public func activateCursor() {
    selectSquare(cursorSquare)
  }

  public func drawArrow(from: Square, to: Square) {
    guard annotationMode else { return }
    addAnnotation(.init(kind: .arrow, from: from.usi, to: to.usi))
  }

  public func toggleAnnotationMode() {
    annotationMode.toggle()
    if annotationMode {
      selection = nil
      pendingPromotion = nil
    }
  }

  public func clearAnnotationsForCurrentNode() {
    annotationsByNode.removeValue(forKey: annotationKey(for: currentNodeID))
    persistAnnotations()
  }

  public func stepBackward() {
    guard let parent = record[currentNodeID].parent else { return }
    show(parent)
    statusText = nil
  }

  public func stepForward() {
    guard let next = record[currentNodeID].children.first else { return }
    show(next)
    statusText = nil
  }

  public func goToLatestMove() {
    var latest = currentNodeID
    while let next = record[latest].children.first { latest = next }
    show(latest)
  }

  public func selectNode(_ id: Int) {
    guard record.nodes.indices.contains(id) else { return }
    show(id)
    statusText = nil
  }

  public func chooseVariation(_ id: Int) { selectNode(id) }

  /// Moves the board to `node` and plays the piece sound when a piece is placed on
  /// or lifted from the board: arriving at a move, or stepping back from one.
  private func show(_ node: RecordNode.ID) {
    let previous = currentNodeID
    currentNodeID = node
    selection = nil
    pendingPromotion = nil
    guard previous != node, defaults.object(forKey: SoundSettings.enabledKey) as? Bool ?? true
    else { return }
    var placed = node
    if record.nodes.indices.contains(previous), record[previous].parent == node {
      placed = previous
    } else if case .special = record[node].move, let parent = record[node].parent,
      parent != previous
    {
      // A move that ends the game (checkmate, repetition) arrives together with its result.
      placed = parent
    }
    if case .move = record[placed].move {
      pieceSound.playPiecePlacement()
    }
  }

  public func saveActiveRecord() {
    let currentEntry = shelf.first(where: { $0.id == activeRecordID })
    let baseName =
      currentEntry?.name
      .replacing(".kifu", with: "")
      .replacing(".kif", with: "") ?? "棋譜"
    let target: URL
    if let activeRecordFileURL, activeRecordFileURL.pathExtension.lowercased() == "kifu" {
      target = activeRecordFileURL
    } else {
      var candidate = recordsDirectory.appendingPathComponent("\(baseName).kifu")
      var suffix = 2
      while FileManager.default.fileExists(atPath: candidate.path) {
        candidate = recordsDirectory.appendingPathComponent("\(baseName)-\(suffix).kifu")
        suffix += 1
      }
      target = candidate
    }
    do {
      try Data(KIFFormat.write(record).utf8).write(to: target, options: .atomic)
      activeRecordFileURL = target
      if let index = shelf.firstIndex(where: { $0.id == activeRecordID }) {
        shelf[index].name = target.lastPathComponent
        shelf[index].fileURL = target
        shelf[index].record = record
      }
      statusText = "\(target.lastPathComponent) を保存しました"
    } catch {
      statusText = "保存に失敗しました: \(error.localizedDescription)"
    }
  }

  public func exportCSA() -> String {
    let text = CSAFormat.write(record)
    if record.csaDropsContent {
      statusText = "CSA 形式では変化・コメント・しおりが出力されません"
    } else {
      statusText = "CSA 形式で出力しました"
    }
    return text
  }

  public func copyCurrentSFEN() { copyToClipboard(currentPosition.sfen) }

  public func copyCurrentUSIPosition() { copyToClipboard(record.usiPosition(at: currentNodeID)) }

  public func importPositionText() {
    do {
      let imported = try GameRecord(usiPosition: pastedPositionText)
      let entry = ShelfRecord(name: "読み込んだ局面", record: imported)
      shelf.insert(entry, at: 0)
      openRecord(entry.id)
      statusText = "局面を読み込みました"
    } catch {
      statusText = "局面を読み込めません: \(error)"
    }
  }

  public func clearStatus() { statusText = nil }

  private func attemptMove(from: Square, to: Square) {
    let position = currentPosition
    let options = position.promotionOptions(from: from, to: to)
    if options == .forced {
      submit(.normal(from: from, to: to, promote: true))
      return
    }
    if options == .optional {
      let promotes = Move.normal(from: from, to: to, promote: true)
      let doesNotPromote = Move.normal(from: from, to: to, promote: false)
      if position.isLegal(promotes) || position.isLegal(doesNotPromote) {
        pendingPromotion = PromotionChoice(from: from, to: to)
        statusText = nil
      } else if case .failure(let error) = position.validate(doesNotPromote) {
        statusText = moveErrorText(error)
      }
      return
    }
    submit(.normal(from: from, to: to, promote: false))
  }

  private func attemptDrop(kind: PieceKind, to: Square) {
    submit(.drop(kind: kind, to: to))
  }

  private func submit(_ move: Move) {
    if let gameController, activeRecordID == liveRecordID, isGameActive {
      guard currentNodeID == gameController.game?.current else {
        statusText = "着手するには対局へ戻ってください。"
        return
      }
      let instant = ContinuousClock.now
      selection = nil
      pendingPromotion = nil
      Task {
        let submission = await gameController.submitHumanMove(move, at: instant)
        guard activeRecordID == liveRecordID else { return }
        switch submission {
        case .accepted:
          statusText = nil
        case .rejected(let error):
          statusText = moveErrorText(error)
        case .notYourTurn:
          statusText = gameInputBlockingMessage ?? "現在はあなたの手番ではありません。"
        case .ignoredAfterEnd:
          statusText = "対局は終了しています。"
        case .timedOut:
          statusText = "持ち時間が切れました。"
        }
      }
      return
    }
    do {
      let id = try record.append(.move(move), to: currentNodeID)
      show(id)
      statusText = nil
      if let index = shelf.firstIndex(where: { $0.id == activeRecordID }) {
        shelf[index].record = record
      }
    } catch RecordError.illegalMove(_, let error) {
      statusText = moveErrorText(error)
    } catch let error as MoveError {
      statusText = moveErrorText(error)
    } catch {
      statusText = "指し手を記録できません: \(error)"
    }
  }

  private func moveErrorText(_ error: MoveError) -> String {
    switch error {
    case .invalidUSI: "USI 指し手が不正です"
    case .emptySource: "移動元に駒がありません"
    case .notYourPiece: "手番側の駒ではありません"
    case .noPieceInHand: "その駒は持ち駒にありません"
    case .occupiedSquare: "移動先に自分の駒があります"
    case .nifu: "二歩です"
    case .deadRankDrop: "その段には駒を打てません"
    case .mustPromote: "この駒は成る必要があります"
    case .cannotPromote: "この駒は成れません"
    case .illegalMovement: "その駒はそこへ動けません"
    case .leavesKingInCheck: "王手を放置できません"
    case .cannotCaptureKing: "玉は取れません"
    case .uchifuzume: "打ち歩詰めです"
    case .handOverflow: "持ち駒の上限を超えます"
    }
  }

  private func copyIntoShelf(_ source: URL, data: Data) -> URL? {
    do {
      try FileManager.default.createDirectory(
        at: recordsDirectory, withIntermediateDirectories: true)
      var target = recordsDirectory.appendingPathComponent(source.lastPathComponent)
      var suffix = 2
      while FileManager.default.fileExists(atPath: target.path) {
        let name = source.deletingPathExtension().lastPathComponent
        target = recordsDirectory.appendingPathComponent(
          "\(name)-\(suffix).\(source.pathExtension)")
        suffix += 1
      }
      try data.write(to: target, options: .atomic)
      return target
    } catch {
      return nil
    }
  }

  private func annotationKey(for nodeID: Int) -> String {
    record.path(to: nodeID).dropFirst().compactMap { id in
      switch record[id].move {
      case .move(let move): move.usi
      case .special(let special): special.rawValue
      case .none: nil
      }
    }.joined(separator: " ")
  }

  private func addAnnotation(_ annotation: BoardAnnotation) {
    let key = annotationKey(for: currentNodeID)
    annotationsByNode[key, default: []].append(annotation)
    if activeRecordFileURL == nil { saveActiveRecord() }
    persistAnnotations()
  }

  private func loadAnnotations() {
    guard let fileURL = activeRecordFileURL else { return }
    let sidecar = fileURL.appendingPathExtension("annotations.json")
    guard let data = try? Data(contentsOf: sidecar),
      let loaded = try? JSONDecoder().decode([String: [BoardAnnotation]].self, from: data)
    else { return }
    annotationsByNode = loaded
  }

  private func persistAnnotations() {
    guard let fileURL = activeRecordFileURL else { return }
    do {
      let data = try JSONEncoder().encode(annotationsByNode)
      try data.write(to: fileURL.appendingPathExtension("annotations.json"), options: .atomic)
    } catch {
      statusText = "注釈を保存できません: \(error.localizedDescription)"
    }
  }

  private func loadPromotionFixture() {
    do {
      let position = try Position(sfen: "5k3/9/4P4/9/9/9/9/9/4K4 b - 1")
      let entry = ShelfRecord(name: "成り選択の局面", record: GameRecord(initialPosition: position))
      shelf.insert(entry, at: 0)
      openRecord(entry.id)
    } catch { statusText = "テスト局面を作れません: \(error)" }
  }

  private func loadIllegalFixture() {
    createNewRecord()
  }

  private func loadMidgameFixture() {
    do {
      let position = try Position(sfen: "4k4/9/9/9/9/9/9/9/4K4 b P2r 1")
      let entry = ShelfRecord(name: "中盤・持ち駒あり", record: GameRecord(initialPosition: position))
      shelf.insert(entry, at: 0)
      openRecord(entry.id)
    } catch { statusText = "テスト局面を作れません: \(error)" }
  }

  private func loadVariationFixture() {
    var variationRecord = GameRecord()
    do {
      let first = try variationRecord.append(
        .move(try Move(usi: "7g7f")), to: GameRecord.rootID)
      let branch = first
      _ = try variationRecord.append(.move(try Move(usi: "3c3d")), to: branch)
      _ = try variationRecord.append(.move(try Move(usi: "8c8d")), to: branch)
      let entry = ShelfRecord(name: "変化のある棋譜", record: variationRecord)
      shelf.insert(entry, at: 0)
      openRecord(entry.id)
      currentNodeID = branch
    } catch { statusText = "変化局面を作れません: \(error)" }
  }

  private func loadErrorShelfFixture() {
    openBundledSample()
    shelf.insert(
      ShelfRecord(name: "broken.kifu", errorMessage: "2行目: 不正な指し手です: 7g7e"),
      at: 0)
    statusText = "broken.kifu: 2行目: 不正な指し手です — サンプル棋譜を表示中"
  }

  private func loadAnnotationFixture() {
    openBundledSample()
    annotationMode = true
    selectSquare(Square(file: 7, rank: 7))
    drawArrow(from: Square(file: 7, rank: 7), to: Square(file: 7, rank: 6))
  }

  private func copyToClipboard(_ text: String) {
    #if os(macOS)
      importAppKitPasteboard(text)
    #elseif os(iOS)
      importUIKitPasteboard(text)
    #endif
    statusText = "クリップボードにコピーしました"
  }
}

#if os(macOS)
  import AppKit
  @MainActor private func importAppKitPasteboard(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
  }
#elseif os(iOS)
  import UIKit
  @MainActor private func importUIKitPasteboard(_ text: String) {
    UIPasteboard.general.string = text
  }
#endif
