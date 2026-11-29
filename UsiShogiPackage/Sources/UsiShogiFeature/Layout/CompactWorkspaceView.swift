import SwiftUI

struct CompactWorkspaceView: View {
  @Bindable var model: ShogiSessionModel
  @Binding var selectedPanel: WorkspacePanel
  let exportCSA: () -> Void

  var body: some View {
    GeometryReader { geometry in
      let panelHeight = min(140, max(60, geometry.size.height * 0.14))
      VStack(spacing: 6) {
        StatusBannerView(statusText: model.statusText, clear: model.clearStatus)
        WorkspaceActionBar(model: model, compact: true, exportCSA: exportCSA)
        BoardWorkspaceColumn(model: model)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .layoutPriority(1)
        Picker("表示", selection: $selectedPanel) {
          Text("手順").tag(WorkspacePanel.steps)
          Text("検討").tag(WorkspacePanel.analysis)
          Text("棋譜棚").tag(WorkspacePanel.shelf)
        }
        .controlSize(.large)
        .pickerStyle(.segmented)
        .frame(minHeight: 44)
        .accessibilityIdentifier("compact-panel-switcher")
        if model.pendingPromotion == nil {
          ScrollView {
            Group {
              switch selectedPanel {
              case .steps: MoveListView(model: model)
              case .analysis:
                VStack(spacing: 8) {
                  CandidatePanelView(candidates: [], statusText: "")
                    .frame(height: 240)
                  PositionTransferView(model: model)
                }
              case .shelf: RecordShelfView(model: model).frame(minHeight: 420)
              }
            }
            .frame(minHeight: panelHeight)
          }
          .frame(height: panelHeight)
          .accessibilityIdentifier("compact-panel-content")
        }
      }
      .padding(.horizontal, 8)
      .frame(maxWidth: 760)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .accessibilityIdentifier("compact-workspace")
  }
}
