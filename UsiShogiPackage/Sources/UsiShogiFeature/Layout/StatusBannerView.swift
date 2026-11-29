import SwiftUI

struct StatusBannerView: View {
  let statusText: String?
  let clear: () -> Void

  var body: some View {
    HStack(spacing: 6) {
      if let statusText {
        Image(systemName: isError(statusText) ? "exclamationmark.circle.fill" : "info.circle.fill")
          .foregroundStyle(isError(statusText) ? SwiftUI.Color.red : SwiftUI.Color.secondary)
          .accessibilityHidden(true)
        Text(statusText)
          .foregroundStyle(isError(statusText) ? SwiftUI.Color.red : SwiftUI.Color.primary)
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
        Button(action: clear) {
          Image(systemName: "xmark")
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("状態メッセージを閉じる")
      } else {
        Text(" ")
          .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
          .accessibilityHidden(true)
      }
    }
    .font(.caption)
    .padding(.horizontal, 8)
    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
    .background(
      statusText == nil ? SwiftUI.Color.clear : SwiftUI.Color.orange.opacity(0.1),
      in: RoundedRectangle(cornerRadius: 6)
    )
    .accessibilityIdentifier("inline-status")
  }

  private func isError(_ text: String) -> Bool {
    ["失敗", "不正", "二歩", "動け", "放置", "読み込めません", "ありません", "できません", "必要があります"]
      .contains { text.contains($0) }
  }
}
