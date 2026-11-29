import ShogiCore
import SwiftUI

struct BoardWorkspaceColumn: View {
  @Bindable var model: ShogiSessionModel

  var body: some View {
    VStack(spacing: 8) {
      if let controller = model.gameController {
        LiveGameBar(model: model, controller: controller)
      }
      HStack {
        Label(
          model.currentPosition.sideToMove == .sente ? "先手番" : "後手番",
          systemImage: "circle.fill"
        )
        .font(.subheadline.weight(.semibold))
        Spacer()
        Text("\(model.record[model.currentNodeID].ply)手目")
          .font(.caption.monospacedDigit())
          .foregroundStyle(.secondary)
      }
      if model.pendingPromotion != nil {
        HStack(spacing: 10) {
          Text("成りますか？").font(.subheadline.weight(.semibold))
          Button {
            model.choosePromotion(true)
          } label: {
            Text("成る").frame(minHeight: 44).contentShape(Rectangle())
          }
          .buttonStyle(.borderedProminent)
          .accessibilityIdentifier("promote-yes")
          Button {
            model.choosePromotion(false)
          } label: {
            Text("成らない").frame(minHeight: 44).contentShape(Rectangle())
          }
          .buttonStyle(.bordered)
          .accessibilityIdentifier("promote-no")
        }
        .frame(maxWidth: .infinity)
        .padding(8)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
      }
      BoardView(model: model)
        .frame(maxHeight: .infinity)
      if model.annotationMode {
        HStack {
          Label("注釈モード：ドラッグで矢印、タップでマーク", systemImage: "pencil.tip.crop.circle")
            .font(.caption)
          Spacer()
          Button {
            model.clearAnnotationsForCurrentNode()
          } label: {
            Text("この局面を消去").frame(minHeight: 44).contentShape(Rectangle())
          }
          .accessibilityIdentifier("clear-node-annotations")
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
  }
}
