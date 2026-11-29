import Foundation
import ShogiCore
import Testing

@testable import UsiShogiFeature

struct UsiShogiFeatureTests {
  @Test @MainActor
  func illegalMoveKeepsPositionAndShowsReason() throws {
    let directory = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = ShogiSessionModel(recordsDirectory: directory, launchArguments: [])
    let before = model.currentPosition.sfen

    model.selectSquare(Square(file: 7, rank: 7))
    model.selectSquare(Square(file: 7, rank: 5))

    #expect(model.currentPosition.sfen == before)
    #expect(model.record.nodes.count == 1)
    #expect(model.statusText == "その駒はそこへ動けません")
  }

  @Test @MainActor
  func optionalPromotionRequiresAnInlineChoice() throws {
    let directory = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = ShogiSessionModel(
      recordsDirectory: directory, launchArguments: ["--ui-test-promotion"])

    model.selectSquare(Square(file: 5, rank: 3))
    model.selectSquare(Square(file: 5, rank: 2))

    #expect(
      model.pendingPromotion
        == PromotionChoice(from: Square(file: 5, rank: 3), to: Square(file: 5, rank: 2)))
    #expect(model.record.nodes.count == 1)
    model.choosePromotion(true)
    #expect(model.currentPosition.piece(at: Square(file: 5, rank: 2))?.kind == .promotedPawn)
    #expect(model.record.nodes.count == 2)
  }

  @Test @MainActor
  func enteringAnnotationModeCancelsPendingMove() throws {
    let directory = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = ShogiSessionModel(recordsDirectory: directory, launchArguments: [])
    let startingPosition = model.currentPosition.sfen

    model.selectSquare(Square(file: 7, rank: 7))
    model.toggleAnnotationMode()
    model.selectSquare(Square(file: 7, rank: 6))

    #expect(model.currentPosition.sfen == startingPosition)
    #expect(model.record.nodes.count == 1)
    #expect(model.currentAnnotations.count == 1)
  }

  @Test @MainActor
  func annotationsAreSavedSeparatelyFromRecordMoves() throws {
    let directory = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = ShogiSessionModel(recordsDirectory: directory, launchArguments: [])
    model.annotationMode = true

    model.selectSquare(Square(file: 7, rank: 7))

    #expect(model.record.nodes.count == 1)
    #expect(model.currentAnnotations.count == 1)
    let savedRecord = try #require(
      model.shelf.first(where: { $0.id == model.activeRecordID })?.fileURL)
    #expect(
      FileManager.default.fileExists(
        atPath: savedRecord.appendingPathExtension("annotations.json").path))
  }

  @Test @MainActor
  func annotationsAreRestoredByPositionPath() throws {
    let directory = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = ShogiSessionModel(recordsDirectory: directory, launchArguments: [])

    model.selectSquare(Square(file: 7, rank: 7))
    model.selectSquare(Square(file: 7, rank: 6))
    model.annotationMode = true
    model.selectSquare(Square(file: 5, rank: 9))
    let fileURL = try #require(
      model.shelf.first(where: { $0.id == model.activeRecordID })?.fileURL)

    let reloaded = ShogiSessionModel(recordsDirectory: directory, launchArguments: [])
    let entry = try #require(
      reloaded.shelf.first(where: { $0.fileURL?.lastPathComponent == fileURL.lastPathComponent }))
    reloaded.openRecord(entry.id)
    let firstMove = try #require(reloaded.record.mainline.dropFirst().first)
    reloaded.selectNode(firstMove)

    #expect(reloaded.currentAnnotations.count == 1)
  }

  @Test @MainActor
  func savingSeparateNewRecordsDoesNotOverwriteEarlierFiles() throws {
    let directory = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = ShogiSessionModel(recordsDirectory: directory, launchArguments: [])

    model.saveActiveRecord()
    let firstURL = try #require(
      model.shelf.first(where: { $0.id == model.activeRecordID })?.fileURL)
    model.createNewRecord()
    model.saveActiveRecord()
    let secondURL = try #require(
      model.shelf.first(where: { $0.id == model.activeRecordID })?.fileURL)

    #expect(firstURL != secondURL)
    #expect(FileManager.default.fileExists(atPath: firstURL.path))
    #expect(FileManager.default.fileExists(atPath: secondURL.path))
  }

  @Test @MainActor
  func variationNavigationCanSelectEitherBranch() throws {
    let directory = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = ShogiSessionModel(
      recordsDirectory: directory, launchArguments: ["--simless-variations"])
    let branch = try #require(model.record.nodes.first(where: { $0.children.count == 2 })?.id)
    let children = model.record[branch].children

    model.selectNode(branch)
    model.stepForward()
    #expect(model.currentNodeID == children[0])
    model.chooseVariation(children[1])
    #expect(model.currentNodeID == children[1])
  }

  private func makeTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
      "usi-shogi-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }
}
