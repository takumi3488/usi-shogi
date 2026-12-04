import Foundation
import Observation
import USIEngine

@MainActor @Observable
final class WorkspaceEngines {
  #if os(macOS)
    var useRemote = false
    private(set) var localProfiles: [EngineProfile] = []
    var localProfileID: UUID?
  #else
    let useRemote = true
  #endif

  var remoteAddress: String
  var tokenDraft = ""
  private(set) var remoteProfiles: [RemoteEngineProfile] = []
  var remoteProfileID: String?
  private(set) var isLoading = false
  private(set) var message: String?
  var startErrorMessage: String?

  var hasSelectedEngine: Bool {
    #if os(macOS)
      if !useRemote { return localProfileID != nil }
    #endif
    guard let address = try? endpoint() else { return false }
    return selectedRemoteEngine(at: address) != nil
  }

  var selectedEngineName: String? {
    #if os(macOS)
      if !useRemote {
        return localProfiles.first(where: { $0.id == localProfileID })?.displayName
      }
    #endif
    guard let address = try? endpoint() else { return nil }
    return selectedRemoteEngine(at: address)?.name
  }

  private func selectedRemoteEngine(at address: URL) -> (id: String, name: String)? {
    guard let id = remoteProfileID, !id.isEmpty else { return nil }
    if let profile = remoteProfiles.first(where: {
      $0.id == id && $0.baseURL == address
    }) {
      return (id, profile.displayName)
    }
    guard defaults.string(forKey: Self.addressKey) == address.absoluteString else { return nil }
    return (id, id)
  }

  private let tokenStore = KeychainRemoteTokenStore()
  /// Tokens the keychain refused to store (e.g. an unsigned build); kept until the app quits.
  private var unsavedTokens: [String: String] = [:]
  private let defaults: UserDefaults
  private static let addressKey = "remote-engine-address"
  private static let profileKey = "remote-engine-profile"

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    remoteAddress = defaults.string(forKey: Self.addressKey) ?? ""
    remoteProfileID = defaults.string(forKey: Self.profileKey)
  }

  func reloadLocalProfiles() {
    #if os(macOS)
      do {
        localProfiles = try EngineProfileStore().load()
        if !localProfiles.contains(where: { $0.id == localProfileID }) {
          localProfileID = localProfiles.first?.id
        }
      } catch {
        message = "Mac のエンジン設定を開けません。"
      }
    #endif
  }

  func listRemoteProfiles() async {
    guard !isLoading else { return }
    isLoading = true
    defer { isLoading = false }
    message = nil
    do {
      let address = try endpoint()
      let token = try credential(for: address)
      let profiles = try await listEngines(baseURL: address, token: token)
      guard try endpoint() == address else { return }
      let key = address.absoluteString
      do {
        try tokenStore.save(token, for: key)
        unsavedTokens[key] = nil
      } catch {
        unsavedTokens[key] = token
        message = "トークンを端末に保存できませんでした。アプリを閉じるまでは入力したトークンを使います。"
      }
      tokenDraft = ""
      remoteProfiles = profiles
      if !profiles.contains(where: { $0.id == remoteProfileID }) {
        remoteProfileID = profiles.first?.id
      }
      defaults.set(address.absoluteString, forKey: Self.addressKey)
      if profiles.isEmpty { message = "サーバーにエンジンがありません。" }
    } catch {
      remoteProfiles = []
      message = error.localizedDescription
    }
  }

  func makeClient(forAnalysis: Bool) async throws -> (client: any EngineClient, multiPV: Int?) {
    #if os(macOS)
      if !useRemote {
        guard let profile = localProfiles.first(where: { $0.id == localProfileID }) else {
          throw ConfigurationError.noProfile
        }
        let executable = URL(fileURLWithPath: profile.executablePath)
        let client = try LocalEngineClient.launch(
          executableURL: executable, currentDirectoryURL: executable.deletingLastPathComponent())
        await client.setOptions(profile.optionValues)
        let multiPV = forAnalysis && profile.optionValues["MultiPV"] == nil ? 3 : nil
        return (client, multiPV)
      }
    #endif
    let address = try endpoint()
    let token = try credential(for: address)
    let profile: RemoteEngineProfile
    if let selected = remoteProfiles.first(where: {
      $0.id == remoteProfileID && $0.baseURL == address
    }) {
      profile = selected
    } else if defaults.string(forKey: Self.addressKey) == address.absoluteString,
      let id = remoteProfileID, !id.isEmpty
    {
      profile = RemoteEngineProfile(profileID: id, displayName: id, baseURL: address)
    } else {
      throw ConfigurationError.noProfile
    }
    let client = try connect(profile: profile, token: token)
    defaults.set(profile.id, forKey: Self.profileKey)
    return (client, forAnalysis ? 3 : nil)
  }

  private func listEngines(baseURL: URL, token: String) async throws -> [RemoteEngineProfile] {
    #if DEBUG
      if Self.usesUITestEngine {
        return [
          RemoteEngineProfile(
            profileID: UITestEngineClient.profile.id,
            displayName: UITestEngineClient.profile.name, baseURL: baseURL)
        ]
      }
    #endif
    return try await RemoteEngineDirectory().listEngines(baseURL: baseURL, token: token)
  }

  private func connect(profile: RemoteEngineProfile, token: String) throws -> any EngineClient {
    #if DEBUG
      if Self.usesUITestEngine { return UITestEngineClient() }
    #endif
    return try RemoteEngineClient.connect(profile: profile, token: token)
  }

  #if DEBUG
    private static var usesUITestEngine: Bool {
      ProcessInfo.processInfo.arguments.contains(UITestEngineClient.launchArgument)
    }
  #endif

  private func endpoint() throws -> URL {
    let input = remoteAddress.trimmingCharacters(in: .whitespacesAndNewlines)
    guard var url = URLComponents(string: input), let host = url.host, !host.isEmpty,
      let scheme = url.scheme?.lowercased(), ["https", "wss"].contains(scheme),
      url.user == nil, url.password == nil, url.query == nil, url.fragment == nil
    else { throw ConfigurationError.invalidAddress }
    url.scheme = "https"
    url.host = host.lowercased()
    if url.path == "/" { url.path = "" }
    guard let address = url.url else { throw ConfigurationError.invalidAddress }
    return address
  }

  private func credential(for address: URL) throws -> String {
    let draft = tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    if !draft.isEmpty { return draft }
    if let token = unsavedTokens[address.absoluteString] { return token }
    #if DEBUG
      // Real-API UI tests pass the token here so it is never typed (and logged) by XCTest.
      if let token = ProcessInfo.processInfo.environment["UI_TEST_API_TOKEN"], !token.isEmpty {
        return token
      }
    #endif
    guard let token = try tokenStore.token(for: address.absoluteString), !token.isEmpty else {
      throw ConfigurationError.noToken
    }
    return token
  }

  private enum ConfigurationError: LocalizedError {
    case invalidAddress, noProfile, noToken

    var errorDescription: String? {
      switch self {
      case .invalidAddress: "https:// または wss:// の自宅 API の URL を入力してください。"
      case .noProfile: "エンジンプロファイルを選んでください。"
      case .noToken: "自宅 API のトークンを入力してください。"
      }
    }
  }
}
