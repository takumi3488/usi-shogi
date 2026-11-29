import SwiftUI

struct WideWorkspaceView: View {
  @Bindable var model: ShogiSessionModel
  let exportCSA: () -> Void

  var body: some View {
    HStack(spacing: 10) {
      RecordShelfView(model: model)
        .frame(width: 220)
      Divider()
      VStack(spacing: 8) {
        StatusBannerView(statusText: model.statusText, clear: model.clearStatus)
        WorkspaceActionBar(model: model, compact: false, exportCSA: exportCSA)
        BoardWorkspaceColumn(model: model)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      Divider()
      RecordInspectorView(model: model, exportCSA: exportCSA)
        .frame(width: 310)
    }
    .padding(8)
    .accessibilityIdentifier("wide-workspace")
  }
}
