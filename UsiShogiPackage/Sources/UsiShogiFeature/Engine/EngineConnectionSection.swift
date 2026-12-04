import SwiftUI

struct EngineConnectionSection: View {
  @Bindable var engines: WorkspaceEngines
  let focusedInput: FocusState<WorkspaceInput?>.Binding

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
        Text(message)
          .font(.callout)
          .foregroundStyle(.red)
          .accessibilityIdentifier("engine-connection-message")
      }
    }
    .padding(.vertical, 6)
    .onAppear { engines.reloadLocalProfiles() }
  }
}
