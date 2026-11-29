import SwiftUI

public struct ContentView: View {
  public var body: some View {
    NavigationStack {
      VStack(spacing: 16) {
        Text("Hello, World!")
        #if os(macOS)
          NavigationLink("エンジン") {
            EngineSettingsView()
          }
        #endif
      }
      .padding()
    }
  }

  public init() {}
}
