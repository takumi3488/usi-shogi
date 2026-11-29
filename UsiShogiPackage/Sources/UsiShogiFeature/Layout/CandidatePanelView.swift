import SwiftUI
import USIEngine

struct CandidatePanelView: View {
  let candidates: [AnalysisCandidate]
  let statusText: String

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("検討").font(.headline)
      Text(statusText.isEmpty ? (candidates.isEmpty ? "検討していません" : "検討中") : statusText)
        .font(.caption).foregroundStyle(.secondary)
        .accessibilityIdentifier("analysis-status")
      if candidates.isEmpty {
        ContentUnavailableView(
          "検討していません", systemImage: "chart.xyaxis.line", description: Text("エンジンを準備すると候補手と読み筋を表示します")
        )
        .accessibilityIdentifier("analysis-empty-state")
      } else {
        ForEach(candidates) { candidate in
          VStack(alignment: .leading, spacing: 4) {
            HStack {
              Text("候補 \(candidate.multipv)").font(.subheadline.weight(.semibold))
              Spacer()
              Text(scoreText(candidate.score)).font(.caption.monospacedDigit())
            }
            Text(candidate.pv.joined(separator: " "))
              .font(.caption.monospaced())
              .textSelection(.enabled)
              .fixedSize(horizontal: false, vertical: true)
            if let depth = candidate.depth {
              Text("深さ \(depth)").font(.caption2).foregroundStyle(.secondary)
            }
          }
          .padding(8)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
          .accessibilityIdentifier("analysis-candidate-\(candidate.multipv)")
        }
      }
      Spacer(minLength: 0)
    }
    .padding(12)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .accessibilityIdentifier("analysis-panel")
  }

  private func scoreText(_ score: USIScore?) -> String {
    guard let score else { return "評価なし" }
    switch score {
    case .centipawns(let value, let bound):
      let prefix = bound == .lower ? "以上 " : bound == .upper ? "以下 " : ""
      return "\(prefix)\((Double(value) / 100).formatted(.number.precision(.fractionLength(2))))"
    case .mate(let value, let bound):
      let prefix = bound == .lower ? "以上 " : bound == .upper ? "以下 " : ""
      return "\(prefix)詰み \(value)"
    }
  }
}
