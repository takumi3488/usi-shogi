import SwiftUI

public struct AppSettingsView: View {
  @AppStorage(SoundSettings.enabledKey) private var soundEffectsEnabled = true

  public init() {}

  public var body: some View {
    Form {
      Section {
        Toggle("効果音", isOn: $soundEffectsEnabled)
          .accessibilityIdentifier("sound-effects-toggle")
      } footer: {
        #if os(iOS)
          Text("駒を指したときと棋譜を進める・戻すときに駒音を鳴らします。消音モードでは鳴りません。")
        #else
          Text("駒を指したときと棋譜を進める・戻すときに駒音を鳴らします。")
        #endif
      }
    }
    .formStyle(.grouped)
    #if os(macOS)
      .frame(width: 420)
    #endif
  }
}
