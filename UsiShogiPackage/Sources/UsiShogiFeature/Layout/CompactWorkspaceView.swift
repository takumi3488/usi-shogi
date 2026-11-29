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
          Group {
            switch selectedPanel {
            case .steps:
              ScrollView { MoveListView(model: model) }
            case .analysis:
              CandidatePanelView(model: model, showsPositionTransfer: true)
            case .shelf:
              ScrollView { RecordShelfView(model: model) }
            }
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
