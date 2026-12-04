import ShogiCore
import SwiftUI

struct EngineSetupView: View {
  @Bindable var model: ShogiSessionModel
  @Bindable var engines: WorkspaceEngines
  let focusedInput: FocusState<WorkspaceInput?>.Binding
  @State private var opponent = Opponent.human
  @State private var mainMinutes = 10
  @State private var byoyomiSeconds = 30

  private enum Opponent: String, CaseIterable, Identifiable {
    case human = "人間同士"
    case engineSente = "エンジンが先手"
    case engineGote = "エンジンが後手"

    var id: Self { self }

    var engineSide: ShogiCore.Color? {
      switch self {
      case .human: nil
      case .engineSente: .sente
      case .engineGote: .gote
      }
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      #if os(macOS)
        Picker("接続先", selection: $engines.useRemote) {
          Text("この Mac").tag(false)
          Text("自宅 API").tag(true)
        }
        if !engines.useRemote {
          Picker("エンジン", selection: $engines.localProfileID) {
            Text("未選択").tag(UUID?.none)
            ForEach(engines.localProfiles) { profile in
              Text(profile.displayName).tag(Optional(profile.id))
            }
          }
          NavigationLink("Mac のエンジンを登録・設定") { EngineSettingsView() }
        }
      #endif
      if engines.useRemote {
        TextField("自宅 API の URL（https://）", text: $engines.remoteAddress)
          .textFieldStyle(.roundedBorder)
          .focused(focusedInput, equals: .remoteURL)
          .accessibilityIdentifier("remote-url-field")
          .id(WorkspaceInput.remoteURL)
          #if os(iOS)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
          #endif
        SecureField("API トークン（保存済みなら空欄）", text: $engines.tokenDraft)
          .textFieldStyle(.roundedBorder)
          .focused(focusedInput, equals: .remoteToken)
          .accessibilityIdentifier("remote-token-field")
          .id(WorkspaceInput.remoteToken)
          #if os(iOS)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
          #endif
        Button(engines.isLoading ? "読み込み中" : "エンジン一覧を取得") {
          Task { await engines.listRemoteProfiles() }
        }
        .disabled(engines.isLoading)
        if !engines.remoteProfiles.isEmpty {
          Picker("エンジン", selection: $engines.remoteProfileID) {
            ForEach(engines.remoteProfiles) { profile in
              Text(profile.displayName).tag(Optional(profile.id))
            }
          }
        }
      }
      if let message = engines.message {
        Text(message).font(.caption).foregroundStyle(.secondary)
      }
      Divider()
      Picker("対局", selection: $opponent) {
        ForEach(Opponent.allCases) { Text($0.rawValue).tag($0) }
      }
      Stepper("持ち時間 \(mainMinutes)分", value: $mainMinutes, in: 0...180)
      Stepper("秒読み \(byoyomiSeconds)秒", value: $byoyomiSeconds, in: 0...120)
      Button("対局を始める", systemImage: "play.circle") {
        Task {
          await model.startGame(
            engineSide: opponent.engineSide, mainMinutes: mainMinutes,
            byoyomiSeconds: byoyomiSeconds)
        }
      }
      .disabled(model.isGameActive || model.isStartingEngine)
      .accessibilityIdentifier("start-game")
    }
    .padding(.vertical, 6)
    .onAppear { engines.reloadLocalProfiles() }
  }
}
