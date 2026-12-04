import SwiftUI

struct RecordInspectorView: View {
  @Bindable var model: ShogiSessionModel
  @FocusState private var focusedInput: WorkspaceInput?
  let exportCSA: () -> Void

  var body: some View {
    VStack(spacing: 10) {
      MoveListView(model: model)
        .frame(maxHeight: .infinity)
      Divider()
      CandidatePanelView(model: model)
        .frame(height: 220)
      Divider()
      ScrollView {
        EngineSetupView(model: model, engines: model.engines, focusedInput: $focusedInput)
          .padding(.horizontal, 8)
      }
      .frame(maxHeight: 220)
      .accessibilityIdentifier("game-setup")
      Divider()
      PositionTransferView(model: model, focusedInput: $focusedInput)
      Button(action: exportCSA) {
        Label("CSAで書き出す…", systemImage: "square.and.arrow.up")
          .frame(minHeight: 44).contentShape(Rectangle())
      }
      .accessibilityIdentifier("export-csa")
    }
    .padding(10)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("record-inspector")
  }
}
