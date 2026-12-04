import SwiftUI

struct WorkspacePanelView: View {
  let panel: WorkspacePanel
  let model: ShogiSessionModel
  @Environment(\.dismiss) private var dismiss
  @FocusState private var focusedInput: WorkspaceInput?

  var body: some View {
    NavigationStack {
      Group {
        switch panel {
        case .steps: MoveListView(model: model)
        case .analysis: CandidatePanelView(model: model, showsPositionTransfer: true)
        case .game:
          ScrollView {
            EngineSetupView(model: model, engines: model.engines, focusedInput: $focusedInput)
              .padding(12)
          }
          .accessibilityIdentifier("game-panel")
        case .shelf: RecordShelfView(model: model)
        }
      }
      .navigationTitle(panel.title)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("閉じる") { dismiss() }
            .accessibilityIdentifier("close-workspace-panel")
        }
      }
    }
  }
}
