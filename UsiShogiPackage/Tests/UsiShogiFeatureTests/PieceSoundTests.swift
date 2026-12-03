import Foundation
import ShogiCore
import Testing

@testable import UsiShogiFeature

@MainActor
final class RecordingPieceSound: PieceSoundPlaying {
  private(set) var count = 0
  func playPiecePlacement() { count += 1 }
}

@MainActor
func makeSoundTestModel(soundEnabled: Bool? = nil) throws -> (
  ShogiSessionModel, RecordingPieceSound
) {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
    "usi-shogi-sound-test-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  let suite = "usi-shogi-sound-test-\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suite))
  defaults.removePersistentDomain(forName: suite)
  if let soundEnabled { defaults.set(soundEnabled, forKey: SoundSettings.enabledKey) }
  let sound = RecordingPieceSound()
  let model = ShogiSessionModel(
    recordsDirectory: directory, launchArguments: [], defaults: defaults, pieceSound: sound)
  return (model, sound)
}

@Test @MainActor func pieceSoundPlaysForMovesAndReplayByDefault() throws {
  let (model, sound) = try makeSoundTestModel()

  model.selectSquare(Square(file: 7, rank: 7))
  model.selectSquare(Square(file: 7, rank: 6))
  #expect(sound.count == 1)

  model.stepBackward()
  #expect(sound.count == 2)
  model.stepForward()
  #expect(sound.count == 3)

  // Nothing past the last move, and reselecting the shown move changes nothing.
  model.stepForward()
  model.selectNode(model.currentNodeID)
  #expect(sound.count == 3)
}

@Test @MainActor func pieceSoundIsSilentWhenTurnedOff() throws {
  let (model, sound) = try makeSoundTestModel(soundEnabled: false)

  model.selectSquare(Square(file: 7, rank: 7))
  model.selectSquare(Square(file: 7, rank: 6))
  model.stepBackward()
  model.goToLatestMove()

  #expect(model.record.nodes.count == 2)
  #expect(sound.count == 0)
}

@Test @MainActor func illegalMoveDoesNotPlayPieceSound() throws {
  let (model, sound) = try makeSoundTestModel()

  model.selectSquare(Square(file: 7, rank: 7))
  model.selectSquare(Square(file: 7, rank: 5))

  #expect(model.record.nodes.count == 1)
  #expect(sound.count == 0)
}
