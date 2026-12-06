import Foundation
import Testing

@testable import UsiShogiFeature

@Suite("WorkspaceLayout")
struct WorkspaceLayoutTests {
  // Duo 見開き相当の論理サイズでも盤と検討を同時表示する。
  @Test func duoSpreadSizesUseWideLayout() {
    #expect(WorkspaceLayout.usesWideLayout(width: 720, layoutHeight: 540))
    // iPad の 720×540 ウィンドウからナビゲーションバーを引いた実測の有効高さ。
    #expect(WorkspaceLayout.usesWideLayout(width: 720, layoutHeight: 466))
    #expect(WorkspaceLayout.usesWideLayout(width: 1114, layoutHeight: 720))
  }

  // 既存の横置きワイド表示を維持する。
  @Test func existingWideSizesStayWide() {
    #expect(WorkspaceLayout.usesWideLayout(width: 950, layoutHeight: 550))
    #expect(WorkspaceLayout.usesWideLayout(width: 1180, layoutHeight: 820))
    #expect(WorkspaceLayout.usesWideLayout(width: 1366, layoutHeight: 1024))
  }

  // 狭い iPhone・縦置きはこれまでどおりコンパクト。
  @Test func narrowAndPortraitSizesStayCompact() {
    #expect(!WorkspaceLayout.usesWideLayout(width: 402, layoutHeight: 874))
    #expect(!WorkspaceLayout.usesWideLayout(width: 820, layoutHeight: 1180))
    #expect(!WorkspaceLayout.usesWideLayout(width: 375, layoutHeight: 667))
  }

  // iPhone 横置きは高さが足りず、これまでどおりコンパクト。
  @Test func phoneLandscapeStaysCompact() {
    #expect(!WorkspaceLayout.usesWideLayout(width: 852, layoutHeight: 393))
    #expect(!WorkspaceLayout.usesWideLayout(width: 932, layoutHeight: 430))
    #expect(!WorkspaceLayout.usesWideLayout(width: 956, layoutHeight: 440))
    #expect(!WorkspaceLayout.usesWideLayout(width: 667, layoutHeight: 375))
  }

  // 境界すれすれではコンパクトのまま。
  @Test func justBelowThresholdsStayCompact() {
    #expect(!WorkspaceLayout.usesWideLayout(width: 699, layoutHeight: 540))
    #expect(!WorkspaceLayout.usesWideLayout(width: 720, layoutHeight: 449))
    #expect(!WorkspaceLayout.usesWideLayout(width: 540, layoutHeight: 720))
  }

  // 低い画面では手順を畳み、候補手に高さを譲る。iPad 11 インチ横置き以上は従来どおり並べる。
  @Test func moveListFoldsOnShortWideScreens() {
    #expect(!WorkspaceLayout.showsInlineMoveList(height: 446))
    #expect(!WorkspaceLayout.showsInlineMoveList(height: 626))
    #expect(WorkspaceLayout.showsInlineMoveList(height: 726))
    #expect(WorkspaceLayout.showsInlineMoveList(height: 938))
  }

  // ワイド表示で手順の一覧が使える高さは 4 分の 1 までに抑え、残りを検討へ渡す。
  @Test func moveListHeightIsCappedToLeaveRoomForAnalysis() {
    #expect(abs(WorkspaceLayout.moveListMaxHeight(height: 750) - 187.5) < 0.5)
    #expect(abs(WorkspaceLayout.moveListMaxHeight(height: 1000) - 250) < 0.5)
    // 上限は使える高さの半分を常に下回り、検討のほうが広い。
    #expect(WorkspaceLayout.moveListMaxHeight(height: 938) < 938 / 2)
  }

  // 狭い見開き幅では右の欄を縮めて盤を残し、広い画面では従来の 310pt。
  @Test func sideColumnShrinksOnlyOnNarrowWideScreens() {
    #expect(WorkspaceLayout.sideColumnWidth(totalWidth: 720) == 260)
    #expect(WorkspaceLayout.sideColumnWidth(totalWidth: 1114) == 310)
    #expect(WorkspaceLayout.sideColumnWidth(totalWidth: 1376) == 310)
  }
}
