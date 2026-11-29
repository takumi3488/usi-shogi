#if os(macOS)
  import Foundation
  import Observation
  import USIEngine

  @MainActor
  @Observable
  final class EngineSettingsModel {
    var profiles: [EngineProfile] = []
    var activeProfileID: UUID?
    var engineName: String?
    var engineAuthor: String?
    var options: [USIOption] = []
    var state: USISessionState = .notStarted
    var errorMessage: String?
    /// Latest engine `info string` / stderr line; diagnostics, not errors.
    var lastDiagnostic: String?
    private var session: USIEngineSession?
    private var hasLoaded = false
    private var generation = 0
    private let store = EngineProfileStore()

    var activeProfile: EngineProfile? {
      profiles.first { $0.id == activeProfileID }
    }

    var isBusy: Bool {
      state == .thinking || state == .pondering || state == .analyzing || state == .stopping
    }

    func load() async {
      if hasLoaded {
        if session == nil, let profile = activeProfile { await connect(profile) }
        return
      }
      hasLoaded = true
      do {
        profiles = try store.load()
        activeProfileID = profiles.first?.id
      } catch {
        errorMessage = "エンジン設定を読み込めませんでした: \(error.localizedDescription)"
      }
    }

    func shutdown() {
      generation += 1
      guard let session else { return }
      self.session = nil
      Task { await session.quit() }
    }

    func register(_ url: URL) async {
      let profile = EngineProfile(
        displayName: url.deletingPathExtension().lastPathComponent,
        executablePath: url.path
      )
      profiles.append(profile)
      activeProfileID = profile.id
      saveProfiles()
      await connect(profile)
    }

    func selectProfile(_ id: UUID?) async {
      activeProfileID = id
      guard let profile = activeProfile else { return }
      await connect(profile)
    }

    func value(for option: USIOption) -> String {
      if let value = activeProfile?.optionValues[option.name] { return value }
      return option.defaultValue ?? (option.type == .check ? "false" : "")
    }

    func setValue(_ value: String, for option: USIOption) {
      guard let index = profiles.firstIndex(where: { $0.id == activeProfileID }) else { return }
      profiles[index].optionValues[option.name] = value
      saveProfiles()
    }
    subscript(stringValue option: USIOption) -> String {
      get { value(for: option) }
      set { setValue(newValue, for: option) }
    }

    subscript(checkValue option: USIOption) -> Bool {
      get { value(for: option).lowercased() == "true" }
      set { setValue(newValue ? "true" : "false", for: option) }
    }

    subscript(spinValue option: USIOption) -> Int {
      get { Int(value(for: option)) ?? Int(option.defaultValue ?? "0") ?? 0 }
      set { setValue(String(newValue), for: option) }
    }

    func fireButton(_ option: USIOption) {
      guard let session else { return }
      let settings = activeProfile?.optionValues.mapValues(USIOptionSetting.value) ?? [:]
      Task {
        await session.setOptionDrafts(settings)
        await session.setOptionDraft(name: option.name, setting: .button)
        if !isBusy { await session.prepare() }
      }
    }

    func prepare() {
      guard let session else { return }
      let settings = activeProfile?.optionValues.mapValues(USIOptionSetting.value) ?? [:]
      Task {
        await session.setOptionDrafts(settings)
        await session.prepare()
      }
    }

    private func connect(_ profile: EngineProfile) async {
      generation += 1
      let currentGeneration = generation
      if let session { await session.quit(gracePeriod: .zero) }
      guard generation == currentGeneration else { return }
      session = nil
      engineName = nil
      engineAuthor = nil
      options = []
      state = .notStarted
      errorMessage = nil
      lastDiagnostic = nil
      do {
        let executable = URL(fileURLWithPath: profile.executablePath)
        let transport = try ProcessTransport(
          executableURL: executable,
          currentDirectoryURL: executable.deletingLastPathComponent()
        )
        let newSession = USIEngineSession(transport: transport)
        session = newSession
        await newSession.setOptionDrafts(
          profile.optionValues.mapValues(USIOptionSetting.value)
        )
        guard generation == currentGeneration else {
          await newSession.quit(gracePeriod: .zero)
          return
        }
        Task { await readEvents(from: newSession, generation: currentGeneration) }
        await newSession.start()
      } catch {
        errorMessage = "エンジンを起動できませんでした: \(error.localizedDescription)"
        state = .crashed
      }
    }

    private func readEvents(from session: USIEngineSession, generation currentGeneration: Int) async
    {
      for await event in session.events {
        guard generation == currentGeneration else { continue }
        switch event {
        case .state(let snapshot): state = snapshot.session
        case .engineName(let value): engineName = value
        case .engineAuthor(let value): engineAuthor = value
        case .option(let value): options.append(value)
        case .diagnostic(let value): lastDiagnostic = value
        case .terminated(let status):
          if status != 0 { errorMessage = "エンジンが終了しました (\(status))" }
        case .commandSent, .info, .bestMove: break
        }
      }
    }

    private func saveProfiles() {
      do { try store.save(profiles) } catch {
        errorMessage = "エンジン設定を保存できませんでした: \(error.localizedDescription)"
      }
    }
  }
#endif
