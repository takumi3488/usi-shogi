import Foundation
import Testing
import USIEngine

@Test func sessionUsesInMemoryTransportForHandshake() async {
  let transport = InMemoryUSITransport()
  let session = USIEngineSession(transport: transport)
  var events = session.events.makeAsyncIterator()

  await session.start()
  #expect(await transport.sent() == ["usi"])
  await transport.emitLine("id name Test Engine")
  await transport.emitLine("usiok")

  var sawName = false
  var sawConfiguring = false
  while let event = await events.next() {
    if case .engineName("Test Engine") = event { sawName = true }
    if case .state(let state) = event, state.session == .configuring {
      sawConfiguring = true
      break
    }
  }
  #expect(sawName)
  #expect(sawConfiguring)

  await session.setOptionDraft(name: "USI_Hash", setting: .value("64"))
  await session.prepare()
  #expect(await transport.sent() == ["usi", "setoption name USI_Hash value 64", "isready"])
  await transport.emitLine("readyok")
  while let event = await events.next() {
    if case .state(let state) = event, state.session == .ready { break }
  }
  #expect((await session.snapshot()).readyAcknowledged)
  await session.quit(gracePeriod: .zero)
  #expect(await transport.sent().last == "quit")
}

#if os(macOS)
  @Test func processTransportSplitsOutputAndSeparatesStderr() async throws {
    let python = URL(fileURLWithPath: "/usr/bin/python3")
    guard FileManager.default.isExecutableFile(atPath: python.path) else { return }
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let script = directory.appending(path: "fake_engine.py")
    try Data(
      "import sys, time\nsys.stderr.write('diagnostic only\\n'); sys.stderr.flush()\nsys.stdout.write('id name Fake'); sys.stdout.flush()\ntime.sleep(0.03)\nsys.stdout.write('\\r\\nusiok\\n'); sys.stdout.flush()\nfor line in sys.stdin:\n    if line.strip() == 'quit': break\n"
        .utf8
    ).write(to: script)

    let transport = try ProcessTransport(
      executableURL: python,
      currentDirectoryURL: directory,
      arguments: [script.path]
    )
    var iterator = transport.events.makeAsyncIterator()
    try await transport.send("usi")
    var lines: [String] = []
    var diagnostics: [String] = []
    while lines.count < 2 || diagnostics.isEmpty {
      guard let event = await iterator.next() else { break }
      switch event {
      case .line(let line): lines.append(line)
      case .diagnostic(let value): diagnostics.append(value)
      case .terminated: break
      }
    }
    #expect(lines == ["id name Fake", "usiok"])
    #expect(diagnostics == ["diagnostic only"])
    try await transport.send("quit")
    await transport.terminate(after: .seconds(1))
  }
#endif
