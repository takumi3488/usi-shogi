import Foundation

public struct EngineProfile: Sendable, Equatable, Codable, Identifiable {
  public let id: UUID
  public var displayName: String
  public var executablePath: String
  public var optionValues: [String: String]

  public init(
    id: UUID = UUID(),
    displayName: String,
    executablePath: String,
    optionValues: [String: String] = [:]
  ) {
    self.id = id
    self.displayName = displayName
    self.executablePath = executablePath
    self.optionValues = optionValues
  }
}

public struct EngineProfileStore: Sendable {
  public let fileURL: URL

  public init(fileURL: URL? = nil) {
    if let fileURL {
      self.fileURL = fileURL
    } else {
      let support = FileManager.default.urls(
        for: .applicationSupportDirectory, in: .userDomainMask)[0]
      self.fileURL = support.appending(path: "UsiShogi/engine-profiles.json")
    }
  }

  public func load() throws -> [EngineProfile] {
    guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
    let data = try Data(contentsOf: fileURL)
    return try JSONDecoder().decode([EngineProfile].self, from: data)
  }

  public func save(_ profiles: [EngineProfile]) throws {
    let directory = fileURL.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(profiles)
    try data.write(to: fileURL, options: .atomic)
  }
}
