import SwiftUI

struct WorkspacePanelView: View {
  let panel: WorkspacePanel
  let model: ShogiSessionModel
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Group {
        switch panel {
        case .steps: MoveListView(model: model)
        case .analysis: CandidatePanelView(model: model, showsPositionTransfer: true)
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
