import SwiftUI
import UsiShogiFeature

@MainActor
@main
struct UsiShogiApp: App {
  init() {
    #if DEBUG && os(iOS)
      SimlessHost.startIfRequested()
    #endif
  }

  var body: some Scene {
    WindowGroup {
      ContentView()
    }
    #if os(macOS)
      .commands { ShogiCommands() }
    #endif
    #if os(macOS)
      Settings { AppSettingsView() }
    #endif
  }
}
