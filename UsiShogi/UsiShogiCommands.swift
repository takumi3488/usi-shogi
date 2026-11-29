import SwiftUI
import UsiShogiFeature

@MainActor
struct ShogiCommands: Commands {
  @FocusedValue(\.shogiSessionModel) private var model

  var body: some Commands {
    CommandGroup(replacing: .newItem) {
      Button("棋譜を開く…") { model?.isImporterPresented = true }
        .keyboardShortcut("o", modifiers: .command)
      Button("新しい棋譜") { model?.createNewRecord() }
        .keyboardShortcut("n", modifiers: .command)
    }
    CommandGroup(replacing: .saveItem) {
      Button("棋譜を保存") { model?.saveActiveRecord() }
        .keyboardShortcut("s", modifiers: .command)
    }
    CommandMenu("手順") {
      Button("一手戻る") { model?.stepBackward() }
      Button("一手進む") { model?.stepForward() }
      Button("最新手へ") { model?.goToLatestMove() }
    }
  }
}
