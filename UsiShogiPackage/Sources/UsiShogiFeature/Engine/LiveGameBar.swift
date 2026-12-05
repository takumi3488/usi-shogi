import ShogiCore
import SwiftUI

struct LiveGameBar: View {
  let model: ShogiSessionModel
  let controller: GameController
  @State private var confirmation: Action?

  private enum Action: String {
    case resign = "投了"
    case declare = "入玉宣言"
    case abort = "中断"
  }

  var body: some View {
    if let game = controller.game {
      VStack(alignment: .leading, spacing: 6) {
        HStack {
          if game.result == nil {
            TimelineView(.periodic(from: .now, by: 0.2)) { _ in
              let now = ContinuousClock.now
              Text(
                "先 \(timeText(.sente, game: game, now: now))・後 \(timeText(.gote, game: game, now: now))"
              )
              .monospacedDigit()
            }
            if controller.status == .playing {
              Menu {
                Button("投了", role: .destructive) { confirmation = .resign }
                Button("入玉宣言") { confirmation = .declare }
                Button("中断", role: .destructive) { confirmation = .abort }
              } label: {
                Text("対局操作")
                  .font(.callout.weight(.semibold))
                  .frame(minWidth: 88, minHeight: 44)
                  .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                  .contentShape(Rectangle())
              }
              .accessibilityIdentifier("game-actions-menu")
            } else if controller.status == .starting {
              Button("中断") { confirmation = .abort }
                .font(.callout)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
          } else if let result = game.result {
            Text(resultText(result))
          }
          Spacer(minLength: 0)
          if !model.isAtLivePosition {
            Button("対局へ戻る", action: model.returnToLiveGame)
              .font(.callout)
              .frame(minHeight: 44)
              .contentShape(Rectangle())
              .accessibilityIdentifier("return-to-game")
          }
        }
        if controller.status == .starting {
          HStack(spacing: 6) {
            ProgressView().controlSize(.small).accessibilityHidden(true)
            Text("エンジンの準備中")
          }
        } else if controller.status == .playing,
          game.player(game.sideToMove) == .engine
        {
          HStack(spacing: 6) {
            ProgressView().controlSize(.small).accessibilityHidden(true)
            Text("エンジン思考中")
          }
        }
        if controller.status != .starting, !controller.statusMessage.isEmpty {
          Text(controller.statusMessage).foregroundStyle(.secondary)
        }
        if let confirmation {
          HStack(spacing: 10) {
            Text("\(confirmation.rawValue)しますか？")
            Spacer(minLength: 0)
            Button("\(confirmation.rawValue)する", role: .destructive) {
              self.confirmation = nil
              Task {
                switch confirmation {
                case .resign: await controller.resign()
                case .declare: await controller.declareWin()
                case .abort: await controller.abort()
                }
              }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .font(.callout)
            .accessibilityIdentifier("confirm-game-action")
            Button("取り消す") { self.confirmation = nil }
              .buttonStyle(.bordered)
              .controlSize(.large)
              .font(.callout)
              .accessibilityIdentifier("cancel-game-action")
          }
        }
      }
      .font(.caption)
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("live-game-bar")
      .onChange(of: model.isGameInputBlocked) { _, blocked in
        if !blocked { model.clearInputBlockingNotice() }
      }
    }
  }

  private func timeText(_ side: ShogiCore.Color, game: Game, now: GameClock.Instant) -> String {
    let remaining = game.clock.remainingMain(at: now)
    var seconds = (side == .sente ? remaining.sente : remaining.gote) / 1_000
    var prefix = ""
    if seconds == 0, game.clock.running?.color == side, let deadline = game.clock.deadline {
      let duration = max(.zero, now.duration(to: deadline)).components
      seconds = duration.seconds + (duration.attoseconds > 0 ? 1 : 0)
      prefix = "秒読み "
    }
    return prefix
      + "\(seconds / 60):\((seconds % 60).formatted(.number.precision(.integerLength(2))))"
  }

  private func resultText(_ result: GameResult) -> String {
    func side(_ color: ShogiCore.Color) -> String { color == .sente ? "先手" : "後手" }
    return switch result {
    case .resignation(let loser): "\(side(loser))が投了"
    case .checkmate(let winner): "詰み・\(side(winner))の勝ち"
    case .declaration(let winner): "入玉宣言・\(side(winner))の勝ち"
    case .repetitionDraw: "千日手"
    case .perpetualCheck(let loser): "連続王手の千日手・\(side(loser))の負け"
    case .timeout(let loser): "\(side(loser))の時間切れ"
    case .interrupted(.disconnected): "切断による中断"
    case .interrupted(.engineCrashed): "エンジン停止による中断"
    case .interrupted(.engineProtocolError): "エンジンの違反による中断"
    case .interrupted(.userAbort): "対局を中断"
    }
  }
}
