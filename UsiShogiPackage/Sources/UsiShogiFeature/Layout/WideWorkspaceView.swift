import SwiftUI

struct WideWorkspaceView: View {
  @Bindable var model: ShogiSessionModel
  @Binding var presentedPanel: WorkspacePanel?
  let exportCSA: () -> Void

  var body: some View {
    HStack(spacing: 10) {
      BoardView(model: model, handsBesideBoard: true)
      Divider()
      VStack(spacing: 8) {
        if model.statusText != nil {
          StatusBannerView(statusText: model.statusText, clear: model.clearStatus)
        }
        WorkspaceActionBar(model: model, compact: true, exportCSA: exportCSA)
        BoardWorkspaceControls(model: model)
        HStack(spacing: 8) {
          Button {
            presentedPanel = .game
          } label: {
            Label(WorkspacePanel.game.title, systemImage: "play.circle")
              .frame(maxWidth: .infinity, minHeight: 44)
              .contentShape(Rectangle())
          }
          .accessibilityIdentifier("workspace-panel-game")
          Button {
            presentedPanel = .shelf
          } label: {
            Label(WorkspacePanel.shelf.title, systemImage: "books.vertical")
              .frame(maxWidth: .infinity, minHeight: 44)
              .contentShape(Rectangle())
          }
          .accessibilityIdentifier("workspace-panel-shelf")
        }
        Divider()
        MoveListView(model: model)
        Divider()
        CandidatePanelView(model: model, showsPositionTransfer: true)
      }
      .frame(width: 310)
    }
    .padding(8)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("wide-workspace")
  }
}
