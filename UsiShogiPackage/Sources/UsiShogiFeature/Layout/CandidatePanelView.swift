import SwiftUI
import USIEngine

public struct CandidatePanelView: View {
  let model: ShogiSessionModel
  var showsPositionTransfer = false

  public init(model: ShogiSessionModel, showsPositionTransfer: Bool = false) {
    self.model = model
    self.showsPositionTransfer = showsPositionTransfer
  }

  @FocusState private var focusedInput: WorkspaceInput?
  @State private var showSetup = false

  private var candidates: [AnalysisCandidate] { model.displayedCandidates }
  private var statusText: String {
    model.analysisController?.statusMessage ?? ""
  }

  public var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          HStack {
            Text("検討").font(.headline)
            Spacer(minLength: 0)
            if model.analysisController == nil {
              Button("検討を始める", systemImage: "play.fill") {
                Task { await model.beginAnalysis() }
              }
              .buttonStyle(.borderedProminent)
              .controlSize(.large)
              .disabled(model.isGameActive || model.isStartingEngine)
              .accessibilityIdentifier("start-analysis")
            } else {
              Button("検討を停止") { Task { await model.endAnalysis() } }
            }
          }
          if let error = model.engines.startErrorMessage {
            Text(error)
              .font(.callout)
              .foregroundStyle(.red)
              .accessibilityIdentifier("start-error")
          }
          Label {
            if let engineName = model.engines.selectedEngineName {
              Text("選択中のエンジン: \(engineName)")
            } else {
              Text("未接続 — 接続設定を開いてエンジン一覧を取得してください。")
            }
          } icon: {
            Image(systemName: model.engines.hasSelectedEngine ? "checkmark.circle" : "link")
          }
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .accessibilityIdentifier("analysis-connection-status")
          DisclosureGroup("接続設定", isExpanded: $showSetup) {
            EngineConnectionSection(engines: model.engines, focusedInput: $focusedInput)
          }
          Text(
            statusText.isEmpty
              ? (candidates.isEmpty ? "検討していません" : "検討中") : statusText
          )
          .font(.caption).foregroundStyle(.secondary)
          .accessibilityIdentifier("analysis-status")
          if candidates.isEmpty {
            Text("候補手と読み筋はここに表示されます。")
              .font(.caption)
              .foregroundStyle(.secondary)
              .accessibilityIdentifier("analysis-empty-state")
          } else {
            ForEach(candidates) { candidate in
              VStack(alignment: .leading, spacing: 4) {
                HStack {
                  Text("候補 \(candidate.multipv)").font(.subheadline.weight(.semibold))
                  Spacer()
                  Text(scoreText(candidate.score)).font(.caption.monospacedDigit())
                }
                Text(
                  (model.analysisController?.japaneseLine(candidate) ?? candidate.pv)
                    .joined(separator: " ")
                )
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                if let depth = candidate.depth {
                  Text("深さ \(depth)").font(.caption2).foregroundStyle(.secondary)
                }
                if !candidate.pv.isEmpty {
                  Button("変化として追加") { model.addAnalysisVariation(candidate) }
                    .controlSize(.small)
                }
              }
              .padding(8)
              .frame(maxWidth: .infinity, alignment: .leading)
              .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
              .accessibilityElement(children: .contain)
              .accessibilityIdentifier("analysis-candidate-\(candidate.multipv)")
            }
          }
          if showsPositionTransfer {
            PositionTransferView(model: model, focusedInput: $focusedInput)
              .id(WorkspaceInput.positionImport)
          }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      }
      .accessibilityIdentifier("analysis-panel")
      .task(id: focusedInput) {
        guard let input = focusedInput else { return }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        withAnimation(.default) { proxy.scrollTo(input, anchor: .bottom) }
      }
      .onAppear { showSetup = !model.engines.hasSelectedEngine }
      .onChange(of: model.engines.hasSelectedEngine) { _, isSelected in
        if !isSelected { showSetup = true }
      }
    }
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
