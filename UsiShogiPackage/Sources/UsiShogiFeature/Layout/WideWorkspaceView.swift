import SwiftUI

struct WideWorkspaceView: View {
  @Bindable var model: ShogiSessionModel
  @Binding var presentedPanel: WorkspacePanel?
  let exportCSA: () -> Void

  var body: some View {
    GeometryReader { geometry in
      content(
        sideWidth: WorkspaceLayout.sideColumnWidth(totalWidth: geometry.size.width),
        showsMoveList: WorkspaceLayout.showsInlineMoveList(height: geometry.size.height),
        moveListMaxHeight: WorkspaceLayout.moveListMaxHeight(height: geometry.size.height))
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("wide-workspace")
  }

  private func content(sideWidth: CGFloat, showsMoveList: Bool, moveListMaxHeight: CGFloat)
    -> some View
  {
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
          if !showsMoveList { panelButton(.steps, systemImage: "list.number") }
          panelButton(.game, systemImage: "play.circle")
          panelButton(.shelf, systemImage: "books.vertical")
        }
        Divider()
        if showsMoveList {
          MoveListView(model: model)
            .frame(maxHeight: moveListMaxHeight)
          Divider()
        }
        CandidatePanelView(model: model, showsPositionTransfer: true)
      }
      .frame(width: sideWidth)
    }
    .padding(8)
  }

  private func panelButton(_ panel: WorkspacePanel, systemImage: String) -> some View {
    Button {
      presentedPanel = panel
    } label: {
      Label(panel.title, systemImage: systemImage)
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }
    .accessibilityIdentifier("workspace-panel-\(panel.rawValue)")
  }
}
