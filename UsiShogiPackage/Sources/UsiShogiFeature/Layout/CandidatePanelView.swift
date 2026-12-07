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
  /// 読み筋を展開している候補の 1 手目（USI）。候補が入れ替わっても同じ手なら展開を保ち、
  /// 無くなれば自動的に閉じる。
  @State private var expandedFirstMove: String?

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
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
          }
          if let error = model.engines.startErrorMessage {
            Text(error)
              .font(.callout)
              .foregroundStyle(.red)
              .accessibilityIdentifier("start-error")
          }
          // 候補が出ている間は候補を先に出し、接続の情報は後ろに回す(低い画面でも盤と候補を同時に見せる)。
          if candidates.isEmpty { connectionSection }
          Text(
            (statusText.isEmpty
              ? (candidates.isEmpty ? "検討していません" : "検討中") : statusText)
              + (candidates.isEmpty ? "" : "・評価は先手基準")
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
              let line = model.analysisController?.japaneseLine(candidate) ?? candidate.pv
              let moveText = line.first ?? candidate.pv.first ?? "—"
              let isExpanded =
                expandedFirstMove != nil && expandedFirstMove == candidate.pv.first
              VStack(alignment: .leading, spacing: 4) {
                Button {
                  withAnimation(.default.speed(1.5)) {
                    expandedFirstMove = isExpanded ? nil : candidate.pv.first
                  }
                } label: {
                  HStack {
                    CandidateMoveScoreLabel(move: moveText, score: candidate.score)
                      .layoutPriority(1)
                    Spacer(minLength: 8)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                      .font(.caption)
                      .foregroundStyle(.secondary)
                      .accessibilityHidden(true)
                  }
                  .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                  .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("analysis-candidate-toggle-\(candidate.multipv)")
                .accessibilityLabel(AnalysisScoreText.label(move: moveText, score: candidate.score))
                .accessibilityHint(isExpanded ? "読み筋を折りたたみます" : "読み筋を展開します")
                if isExpanded {
                  Text(line.joined(separator: " "))
                    .font(.callout)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("analysis-candidate-line-\(candidate.multipv)")
                  HStack {
                    if let depth = candidate.depth {
                      Text("深さ \(depth)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !candidate.pv.isEmpty {
                      Button("変化として追加") { model.addAnalysisVariation(candidate) }
                        .font(.callout)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                        .accessibilityIdentifier("add-variation-\(candidate.multipv)")
                    }
                  }
                }
              }
              .padding(8)
              .frame(maxWidth: .infinity, alignment: .leading)
              .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
              .accessibilityElement(children: .contain)
              .accessibilityIdentifier("analysis-candidate-\(candidate.multipv)")
            }
          }
          if !candidates.isEmpty { connectionSection }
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

  @ViewBuilder private var connectionSection: some View {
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
  }
}

/// 通常の文字では候補手と評価を同じ行に並べ、収まらない大きい文字のときだけ評価を次の行へ送る。
struct CandidateMoveScoreLabel: View {
  let move: String
  let score: USIScore?

  var body: some View {
    let moveText = Text(move).font(.body.weight(.semibold))
    let scoreText = Text(AnalysisScoreText.compact(for: score)).font(.body.monospacedDigit())
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        moveText.fixedSize()
        scoreText.fixedSize()
      }
      VStack(alignment: .leading, spacing: 2) {
        moveText.fixedSize(horizontal: false, vertical: true)
        scoreText.fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}
