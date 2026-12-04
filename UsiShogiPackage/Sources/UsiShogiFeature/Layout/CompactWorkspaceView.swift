import SwiftUI

struct CompactWorkspaceView: View {
  @Bindable var model: ShogiSessionModel
  @Binding var presentedPanel: WorkspacePanel?
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  let availableSize: CGSize
  let exportCSA: () -> Void

  var body: some View {
    if availableSize.width >= 580 && availableSize.width > availableSize.height {
      HStack(spacing: 8) {
        BoardView(model: model, handsBesideBoard: true)
        ScrollView {
          VStack(spacing: 6) {
            WorkspaceActionBar(model: model, compact: true, exportCSA: exportCSA, columns: 3)
            panelButtons
            status
            BoardWorkspaceControls(model: model)
          }
        }
        .frame(width: max(172, availableSize.width * 0.24))
      }
      .padding(.horizontal, 4)
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("compact-workspace")
    } else {
      if dynamicTypeSize.isAccessibilitySize || availableSize.height < 450 {
        let boardSide = min(availableSize.width - 16, availableSize.height * 0.8)
        ScrollView { stackedWorkspace(boardSide: boardSide) }
          .accessibilityIdentifier("compact-workspace")
      } else {
        stackedWorkspace(boardSide: nil)
          .accessibilityElement(children: .contain)
          .accessibilityIdentifier("compact-workspace")
      }
    }
  }

  private func stackedWorkspace(boardSide: CGFloat?) -> some View {
    VStack(spacing: 6) {
      status
      WorkspaceActionBar(
        model: model, compact: true, exportCSA: exportCSA,
        columns: availableSize.width < 300 ? 3 : 6)
      BoardWorkspaceControls(model: model)
      BoardView(model: model, boardSide: boardSide)
      panelButtons
    }
    .padding(.horizontal, 8)
  }

  @ViewBuilder private var status: some View {
    if model.statusText != nil {
      StatusBannerView(statusText: model.statusText, clear: model.clearStatus)
    }
  }

  private var panelButtons: some View {
    HStack(spacing: 4) {
      ForEach(WorkspacePanel.allCases) { panel in
        Button {
          presentedPanel = panel
        } label: {
          Text(panel.title)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(.quaternary, in: Capsule())
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("workspace-panel-\(panel.rawValue)")
      }
    }
    .font(.subheadline)
    .buttonStyle(.plain)
    .disabled(model.pendingPromotion != nil)
  }
}
