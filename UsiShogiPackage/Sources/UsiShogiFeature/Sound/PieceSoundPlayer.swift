import AVFoundation

enum SoundSettings {
  static let enabledKey = "soundEffectsEnabled"
}

@MainActor
protocol PieceSoundPlaying {
  func playPiecePlacement()
}

@MainActor
final class PieceSoundPlayer: PieceSoundPlaying {
  private var player: AVAudioPlayer?
  private var isLoaded = false

  func playPiecePlacement() {
    if !isLoaded {
      isLoaded = true
      #if os(iOS)
        // Follow the Ring/Silent switch and mix with audio from other apps.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
      #endif
      if let url = Bundle.module.url(forResource: "piece", withExtension: "caf") {
        player = try? AVAudioPlayer(contentsOf: url)
        player?.prepareToPlay()
      }
    }
    guard let player else { return }
    player.currentTime = 0
    player.play()
  }
}
