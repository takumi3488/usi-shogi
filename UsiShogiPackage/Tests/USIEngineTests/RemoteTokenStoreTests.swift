import Testing
import USIEngine

@Test func inMemoryRemoteTokensAreScopedByProfileAndCanBeDeleted() throws {
  let store = InMemoryRemoteTokenStore()
  try store.save("secret-one", for: "first")
  try store.save("secret-two", for: "second")
  #expect(try store.token(for: "first") == "secret-one")
  #expect(try store.token(for: "second") == "secret-two")
  try store.deleteToken(for: "first")
  #expect(try store.token(for: "first") == nil)
  #expect(try store.token(for: "second") == "secret-two")
}
