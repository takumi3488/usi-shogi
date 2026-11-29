import Testing
import USIEngine

@Test func localClientSupersedesQueuedSearchesAndStartsLatest() async {
  var harness = await readyHarness()
  let client = harness.client
  async let firstGo = client.go(search("first"))
  await Task.yield()
  await client.go(search("second"))
  await firstGo
  await waitForSent("go infinite", on: harness.transport)
  await harness.client.go(search("third"))
  await waitForSent("stop", on: harness.transport)
  await harness.transport.emitLine("bestmove 7g7f")

  var events: [EngineClientEvent] = []
  while events.count < 2 {
    guard let event = await harness.events.next() else { break }
    events.append(event)
    if events.contains(where: {
      if case .bestMove(searchID: "first", _, _, stopped: true) = $0 { true } else { false }
    }),
      (await harness.transport.sent()).filter({ $0 == "go infinite" }).count == 2
    {
      break
    }
    await Task.yield()
  }
  #expect(events.contains(.searchFailed(searchID: "second", message: "superseded")))
  #expect(
    events.contains(where: {
      if case .bestMove(searchID: "first", _, _, stopped: true) = $0 { true } else { false }
    }))
  #expect((await harness.transport.sent()).filter { $0 == "go infinite" }.count == 2)

  await harness.transport.terminate(after: .zero)
  var terminal: [EngineClientEvent] = []
  while terminal.count < 2, let event = await harness.events.next() { terminal.append(event) }
  #expect(terminal.contains(.searchFailed(searchID: "third", message: "engine process terminated")))
  #expect(terminal.contains(.closed(reason: "engine process terminated")))
}

@Test func localClientStopReturnsOneStoppedBestmoveAndCrashCloses() async {
  var harness = await readyHarness()
  await harness.client.go(search("stop-me"))
  await waitForSent("go infinite", on: harness.transport)
  await harness.client.stop(searchID: "stop-me")
  await waitForSent("stop", on: harness.transport)
  await harness.transport.emitLine("bestmove 7g7f")

  var received: [EngineClientEvent] = []
  while !received.contains(where: {
    if case .bestMove(searchID: "stop-me", _, _, stopped: true) = $0 { true } else { false }
  }), let event = await harness.events.next() {
    received.append(event)
  }
  #expect(
    received.filter {
      if case .bestMove(searchID: "stop-me", _, _, stopped: true) = $0 { true } else { false }
    }.count == 1)
  #expect((await harness.transport.sent()).filter { $0 == "stop" }.count == 1)
}

@Test func localClientAppliesOptionsOnlyAfterSearchCompletes() async {
  let harness = await readyHarness()
  await harness.client.go(search("options"))
  await waitForSent("go infinite", on: harness.transport)
  await harness.client.setOptions(["MultiPV": "3"])
  #expect(!(await harness.transport.sent()).contains("setoption name MultiPV value 3"))

  await harness.client.stop(searchID: "options")
  await waitForSent("stop", on: harness.transport)
  await harness.transport.emitLine("bestmove 7g7f")
  await waitForSentCount("isready", count: 2, on: harness.transport)
  let sent = await harness.transport.sent()
  #expect(sent.contains("setoption name MultiPV value 3"))
  #expect(sent.filter { $0 == "isready" }.count == 2)
  await harness.client.quit()
}

private struct Harness {
  let transport: InMemoryUSITransport
  let client: LocalEngineClient
  var events: AsyncStream<EngineClientEvent>.Iterator
}

private func readyHarness() async -> Harness {
  let transport = InMemoryUSITransport()
  let client = LocalEngineClient(transport: transport)
  var events = client.events.makeAsyncIterator()
  await client.prepare()
  await transport.emitLine("id name Test Engine")
  await transport.emitLine("usiok")
  await waitForSent("isready", on: transport)
  await transport.emitLine("readyok")
  while let event = await events.next() {
    if case .ready(name: "Test Engine", _, _) = event { break }
  }
  return Harness(transport: transport, client: client, events: events)
}

private func search(_ id: String) -> EngineSearch {
  EngineSearch(
    searchID: id, position: .startPosition, moves: [], mode: .analysis, clock: nil)
}

private func waitForSent(_ line: String, on transport: InMemoryUSITransport) async {
  for _ in 0..<10_000 {
    if await transport.sent().contains(line) { return }
    await Task.yield()
  }
}
private func waitForSentCount(_ line: String, count: Int, on transport: InMemoryUSITransport) async
{
  for _ in 0..<10_000 {
    if await transport.sent().filter({ $0 == line }).count >= count { return }
    await Task.yield()
  }
}
