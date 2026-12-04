import ShogiCore
import SwiftUI

struct EngineSetupView: View {
  @Bindable var model: ShogiSessionModel
  @Bindable var engines: WorkspaceEngines
  let focusedInput: FocusState<WorkspaceInput?>.Binding
  @Environment(\.dismiss) private var dismiss
  @State private var opponent = Opponent.human
  @State private var mainMinutes = 0
  @State private var byoyomiSeconds = 30

  private enum Opponent: String, CaseIterable, Identifiable {
    case human = "人間同士"
    case engineSente = "エンジンが先手"
    case engineGote = "エンジンが後手"

    var id: Self { self }

    var engineSide: ShogiCore.Color? {
      switch self {
      case .human: nil
      case .engineSente: .sente
      case .engineGote: .gote
      }
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Picker("対局相手", selection: $opponent) {
        ForEach(Opponent.allCases) { Text($0.rawValue).tag($0) }
      }
      if opponent.engineSide != nil {
        EngineConnectionSection(engines: engines, focusedInput: focusedInput)
        Divider()
      }
      Stepper("持ち時間 \(mainMinutes)分", value: $mainMinutes, in: 0...180)
      Stepper("秒読み \(byoyomiSeconds)秒", value: $byoyomiSeconds, in: 0...120)
      Button("対局を始める", systemImage: "play.circle") {
        Task {
          await model.startGame(
            engineSide: opponent.engineSide, mainMinutes: mainMinutes,
            byoyomiSeconds: byoyomiSeconds)
          if model.isGameActive { dismiss() }
        }
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.large)
      .disabled(model.isGameActive || model.isStartingEngine)
      .accessibilityIdentifier("start-game")
      if let error = model.engines.startErrorMessage {
        Text(error)
          .font(.callout)
          .foregroundStyle(.red)
          .accessibilityIdentifier("start-error")
      }
    }
    .padding(.vertical, 6)
    .onAppear { engines.reloadLocalProfiles() }
  }
}
