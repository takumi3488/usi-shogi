import ShogiCore
import SwiftUI

struct MoveListView: View {
  @Bindable var model: ShogiSessionModel

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      // 幅が足りれば見出し・前へ・次へ・最新手へを1行にまとめ、手順の一覧と検討に高さを残す。
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) {
          title
          stepButtons
          Spacer(minLength: 0)
          latestButton
        }
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            title
            Spacer()
            latestButton
          }
          stepButtons
        }
      }

      ScrollViewReader { proxy in
        List {
          ForEach(flattenedNodeIDs, id: \.self) { id in
            let node = model.record[id]
            let depth = max(0, model.record.path(to: id).count - 2)
            Button {
              model.selectNode(id)
            } label: {
              HStack(spacing: 6) {
                if depth > 0 {
                  Text(String(repeating: "  ", count: min(depth, 4))).foregroundStyle(.secondary)
                }
                if let parent = node.parent, model.record[parent].children.first != id {
                  Image(systemName: "arrow.turn.down.right").foregroundStyle(.orange)
                    .accessibilityHidden(true)
                }
                Text(moveText(for: id)).lineLimit(1)
                Spacer(minLength: 0)
                if !node.bookmark.isEmpty {
                  Image(systemName: "bookmark.fill").foregroundStyle(.orange)
                }
              }
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.vertical, 2)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .listRowBackground(
              id == model.currentNodeID ? Color.accentColor.opacity(0.16) : Color.clear
            )
            .accessibilityLabel(
              "\(node.ply)手目、\(moveText(for: id))\(node.comment.isEmpty ? "" : "、コメントあり")"
            )
            .accessibilityIdentifier("record-node-\(id)")
            .id(id)
          }
        }
        .listStyle(.plain)
        .onChange(of: model.currentNodeID) { _, id in
          withAnimation(.default) { proxy.scrollTo(id, anchor: .center) }
        }
      }
      .accessibilityIdentifier("move-list")

      if model.record[model.currentNodeID].children.count > 1 {
        VStack(alignment: .leading, spacing: 4) {
          Text("変化").font(.subheadline.weight(.semibold))
          ForEach(model.record[model.currentNodeID].children, id: \.self) { id in
            Button {
              model.chooseVariation(id)
            } label: {
              Label(moveText(for: id), systemImage: "arrow.turn.down.right")
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .accessibilityIdentifier("variation-\(id)")
          }
        }
        .padding(.horizontal, 6)
      }

      let comment = model.record[model.currentNodeID].comment
      if !comment.isEmpty {
        VStack(alignment: .leading, spacing: 3) {
          Text("コメント").font(.subheadline.weight(.semibold))
          Text(comment).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(8)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityIdentifier("record-comment")
      }
    }
    .padding(10)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .focusable()
    .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
      if press.key == .leftArrow { model.stepBackward() } else { model.stepForward() }
      return .handled
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("move-list-panel")
  }

  private var title: some View {
    Text("手順").font(.headline)
  }

  private var latestButton: some View {
    Button {
      model.goToLatestMove()
    } label: {
      Text("最新手へ").frame(minHeight: 44).contentShape(Rectangle())
    }
    .accessibilityIdentifier("go-to-latest")
  }

  private var stepButtons: some View {
    HStack(spacing: 8) {
      Button {
        model.stepBackward()
      } label: {
        Label("前へ", systemImage: "chevron.left")
          .frame(minHeight: 44).contentShape(Rectangle())
      }
      .disabled(model.record[model.currentNodeID].parent == nil)
      .accessibilityIdentifier("step-back")
      Button {
        model.stepForward()
      } label: {
        Label("次へ", systemImage: "chevron.right")
          .frame(minHeight: 44).contentShape(Rectangle())
      }
      .disabled(model.record[model.currentNodeID].children.isEmpty)
      .accessibilityIdentifier("step-forward")
    }
    .buttonStyle(.bordered)
    .fixedSize()
  }

  private var flattenedNodeIDs: [Int] {
    var result: [Int] = []
    var stack = Array(model.record[GameRecord.rootID].children.reversed())
    while let id = stack.popLast() {
      result.append(id)
      stack.append(contentsOf: model.record[id].children.reversed())
    }
    return result
  }

  private func moveText(for id: Int) -> String {
    let node = model.record[id]
    guard let move = node.move else { return "開始局面" }
    switch move {
    case .move(let move):
      guard let parent = node.parent else { return move.usi }
      return KIFFormat.japaneseMoveText(move, before: model.record[parent])
    case .special(let special):
      return switch special {
      case .resign: "投了"
      case .interrupt: "中断"
      case .repetitionDraw: "千日手"
      case .impasse: "持将棋"
      case .timeUp: "切れ負け"
      case .illegalWin: "反則勝ち"
      case .illegalLoss: "反則負け"
      case .enteringKingWin: "入玉宣言"
      case .mate: "詰み"
      case .noMate: "不詰"
      case .draw: "引き分け"
      case .sealedMove: "封じ手"
      }
    }
  }
}
