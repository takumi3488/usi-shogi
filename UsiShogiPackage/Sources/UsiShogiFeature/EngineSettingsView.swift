#if os(macOS)
  import SwiftUI
  import UniformTypeIdentifiers
  import USIEngine

  @MainActor
  public struct EngineSettingsView: View {
    @State private var model = EngineSettingsModel()
    @State private var isSelectingEngine = false

    public init() {}

    public var body: some View {
      Form {
        Section("プロファイル") {
          HStack {
            Picker("エンジン", selection: $model.activeProfileID) {
              ForEach(model.profiles) { profile in
                Text(profile.displayName).tag(Optional(profile.id))
              }
            }
            .onChange(of: model.activeProfileID) { _, id in
              Task { await model.selectProfile(id) }
            }
            Button("登録…") { isSelectingEngine = true }
          }
          if let name = model.engineName { LabeledContent("id name", value: name) }
          if let author = model.engineAuthor { LabeledContent("id author", value: author) }
          LabeledContent("状態", value: model.state.label)
          Button("準備") { model.prepare() }
            .disabled(model.isBusy || (model.state != .configuring && model.state != .ready))
        }

        if !model.options.isEmpty {
          Section("オプション") {
            if model.isBusy {
              Text("変更は次回の準備まで保留されます")
                .foregroundStyle(.secondary)
            }
            ForEach(model.options) { option in
              EngineOptionEditor(option: option, model: model)
            }
          }
        }

        if let error = model.errorMessage {
          Section("エラー") { Text(error).foregroundStyle(.red).textSelection(.enabled) }
        }

        if let diagnostic = model.lastDiagnostic {
          Section("診断") { Text(diagnostic).foregroundStyle(.secondary).textSelection(.enabled) }
        }
      }
      .formStyle(.grouped)
      .frame(minWidth: 520, minHeight: 420)
      .fileImporter(
        isPresented: $isSelectingEngine,
        allowedContentTypes: [.item],
        allowsMultipleSelection: false
      ) { result in
        switch result {
        case .success(let urls):
          guard let url = urls.first else { return }
          Task { await model.register(url) }
        case .failure(let error): model.errorMessage = error.localizedDescription
        }
      }
      .task { await model.load() }
      .onDisappear { model.shutdown() }
    }

  }
  extension USISessionState {
    fileprivate var label: String {
      switch self {
      case .notStarted: "未起動"
      case .waitUsiOK: "USI 応答待ち"
      case .configuring: "設定可能"
      case .waitReadyOK: "準備中"
      case .ready: "待機中"
      case .thinking: "対局中"
      case .pondering: "先読み中"
      case .analyzing: "検討中"
      case .stopping: "停止中"
      case .crashed: "異常終了"
      case .quit: "終了"
      }
    }
  }
#endif
