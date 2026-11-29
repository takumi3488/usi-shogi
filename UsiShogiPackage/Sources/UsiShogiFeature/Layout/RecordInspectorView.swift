import SwiftUI

struct RecordInspectorView: View {
  @Bindable var model: ShogiSessionModel
  let exportCSA: () -> Void

  var body: some View {
    VStack(spacing: 10) {
      MoveListView(model: model)
        .frame(maxHeight: .infinity)
      Divider()
      CandidatePanelView(candidates: [], statusText: "")
        .frame(height: 220)
      Divider()
      PositionTransferView(model: model)
      Button(action: exportCSA) {
        Label("CSAで書き出す…", systemImage: "square.and.arrow.up")
          .frame(minHeight: 44).contentShape(Rectangle())
      }
      .accessibilityIdentifier("export-csa")
    }
    .padding(10)
    .accessibilityIdentifier("record-inspector")
  }
}
