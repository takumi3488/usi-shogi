import Foundation
import Testing
import USIEngine

@Test func profileStorePersistsEnginePathAndOptionDrafts() throws {
  let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let store = EngineProfileStore(fileURL: directory.appending(path: "profiles.json"))
  let profile = EngineProfile(
    displayName: "Local Engine",
    executablePath: "/opt/engines/example",
    optionValues: ["USI_Hash": "64", "USI_Ponder": "true"]
  )
  try store.save([profile])
  #expect(try store.load() == [profile])
}
