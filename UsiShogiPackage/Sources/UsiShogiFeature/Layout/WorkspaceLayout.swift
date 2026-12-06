import Foundation

/// 盤と検討を並べるワイドレイアウトにするかの判定。機種名ではなく実表示領域だけを見る:
/// Duo の見開き相当(720×540 など)でも候補手・評価値・読み筋を盤と同じ画面に出し、
/// 高さの足りない iPhone 横置きや縦置きはこれまでどおりコンパクトにする。
enum WorkspaceLayout {
  /// 右の欄を並べても盤のマスが押せる幅 700pt と、手順・候補の一覧が収まる高さ 450pt を下限にする
  /// (iPhone 17 Pro Max の横置きは 440pt でコンパクトのまま)。
  static func usesWideLayout(width: Double, layoutHeight: Double) -> Bool {
    width >= 700 && width > layoutHeight && layoutHeight >= 450
  }

  /// 右の欄の幅。広い画面では従来の 310pt、Duo の見開き相当の狭い幅では盤を優先して縮める。
  static func sideColumnWidth(totalWidth: Double) -> Double {
    min(310, max(260, totalWidth * 0.36))
  }

  /// 手順の一覧を右の欄に並べる高さ。これより低いと候補手が画面の外に押し出されるので、
  /// 手順は「手順」ボタンのパネルに回し、検討に高さを譲る(手の戻る・進むは操作バーに残る)。
  static func showsInlineMoveList(height: Double) -> Bool {
    height >= 700
  }

  /// 並べて出す手順の一覧の高さの上限。使える高さの 4 分の 1 までに抑え、
  /// 残りを検討(候補・評価値・読み筋)へ渡す。手順は一覧の中をスクロールして全部見られる。
  static func moveListMaxHeight(height: Double) -> Double {
    height * 0.25
  }
}
