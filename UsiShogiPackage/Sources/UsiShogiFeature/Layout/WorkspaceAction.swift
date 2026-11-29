import SwiftUI

struct WorkspaceAction: View {
  enum Kind: String, CaseIterable {
    case open
    case sample
    case save
    case back
    case forward
    case flip
    case annotate
    case exportCSA = "export-csa"

  }

  let kind: Kind
  @Bindable var model: ShogiSessionModel
  let exportCSA: () -> Void

  var body: some View {
    Button(action: perform) {
      Label(title, systemImage: symbol)
        .labelStyle(.titleAndIcon)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.bordered)
    .disabled(isDisabled)
    .accessibilityIdentifier("action-\(kind.rawValue)")
  }

  private var title: String {
    switch kind {
    case .open: "開く"
    case .sample: "サンプル"
    case .save: "保存"
    case .back: "戻る"
    case .forward: "進む"
    case .flip: "盤を反転"
    case .annotate: model.annotationMode ? "注釈中" : "注釈"
    case .exportCSA: "CSA"
    }
  }

  private var symbol: String {
    switch kind {
    case .open: "folder"
    case .sample: "book.closed"
    case .save: "square.and.arrow.down"
    case .back: "chevron.left"
    case .forward: "chevron.right"
    case .flip: "arrow.up.arrow.down"
    case .annotate: "pencil.tip.crop.circle"
    case .exportCSA: "square.and.arrow.up"
    }
  }

  private var isDisabled: Bool {
    switch kind {
    case .back: model.record[model.currentNodeID].parent == nil
    case .forward: model.record[model.currentNodeID].children.isEmpty
    default: false
    }
  }

  private func perform() {
    switch kind {
    case .open: model.isImporterPresented = true
    case .sample: model.openBundledSample()
    case .save: model.saveActiveRecord()
    case .back: model.stepBackward()
    case .forward: model.stepForward()
    case .flip: model.isFlipped.toggle()
    case .annotate: model.toggleAnnotationMode()
    case .exportCSA: exportCSA()
    }
  }
}
