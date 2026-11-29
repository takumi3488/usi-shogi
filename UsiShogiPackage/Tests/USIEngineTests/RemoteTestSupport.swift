import Foundation
import USIEngine

actor ScriptedWebSocketConnection: WebSocketConnection {
  private var queued: [String]
  private var receivers: [CheckedContinuation<String, Error>] = []
  private var sent: [String] = []
  private var pingCount = 0
  private var isFinished = false

  init(frames: [String] = []) {
    queued = frames
  }

  func send(text: String) async throws {
    sent.append(text)
  }

  func receiveText() async throws -> String {
    if !queued.isEmpty { return queued.removeFirst() }
    guard !isFinished else { throw URLError(.networkConnectionLost) }
    return try await withCheckedThrowingContinuation { receivers.append($0) }
  }

  func ping() async throws {
    pingCount += 1
  }

  func close() async {
    finish()
  }

  func enqueue(_ frame: String) {
    if receivers.isEmpty {
      queued.append(frame)
    } else {
      receivers.removeFirst().resume(returning: frame)
    }
  }

  func finish() {
    isFinished = true
    let waiting = receivers
    receivers.removeAll()
    for receiver in waiting {
      receiver.resume(throwing: URLError(.networkConnectionLost))
    }
  }

  func sentFrames() -> [String] { sent }
  func pings() -> Int { pingCount }
}

actor RemoteEventRecorder {
  private var events: [EngineClientEvent] = []

  func append(_ event: EngineClientEvent) {
    events.append(event)
  }

  func waitFor(
    timeoutNanoseconds: UInt64 = 2_000_000_000,
    matching predicate: @Sendable (EngineClientEvent) -> Bool
  ) async throws -> EngineClientEvent {
    let deadline = ContinuousClock.now + .nanoseconds(Int64(timeoutNanoseconds))
    while ContinuousClock.now < deadline {
      if let index = events.firstIndex(where: predicate) {
        return events.remove(at: index)
      }
      try await Task.sleep(nanoseconds: 5_000_000)
    }
    throw RemoteTestError.timedOut
  }

  func contains(where predicate: @Sendable (EngineClientEvent) -> Bool) -> Bool {
    events.contains(where: predicate)
  }
}

actor RemoteDiagnosticRecorder {
  private var messages: [String] = []

  func append(_ message: String) {
    messages.append(message)
  }

  func waitFor(
    timeoutNanoseconds: UInt64 = 2_000_000_000,
    matching predicate: @Sendable (String) -> Bool
  ) async throws -> String {
    let deadline = ContinuousClock.now + .nanoseconds(Int64(timeoutNanoseconds))
    while ContinuousClock.now < deadline {
      if let index = messages.firstIndex(where: predicate) {
        return messages.remove(at: index)
      }
      try await Task.sleep(nanoseconds: 5_000_000)
    }
    throw RemoteTestError.timedOut
  }
}

enum RemoteTestError: Error {
  case timedOut
}

func remoteFrame(_ type: String, fields: [String: Any] = [:], sessionID: String = "session-1")
  -> String
{
  var value: [String: Any] = ["type": type, "sessionID": sessionID]
  fields.forEach { value[$0.key] = $0.value }
  let data = try! JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
  return String(decoding: data, as: UTF8.self)
}

func collectRemoteEvents(from client: RemoteEngineClient) -> (
  RemoteEventRecorder, Task<Void, Never>
) {
  let recorder = RemoteEventRecorder()
  let task = Task {
    for await event in client.events { await recorder.append(event) }
  }
  return (recorder, task)
}
func collectRemoteDiagnostics(from client: RemoteEngineClient) -> (
  RemoteDiagnosticRecorder, Task<Void, Never>
) {
  let recorder = RemoteDiagnosticRecorder()
  let task = Task {
    for await message in client.diagnostics { await recorder.append(message) }
  }
  return (recorder, task)
}
