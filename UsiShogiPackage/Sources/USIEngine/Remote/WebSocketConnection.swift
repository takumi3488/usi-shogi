import Foundation
import os

public protocol WebSocketConnection: Sendable {
  func send(text: String) async throws
  func receiveText() async throws -> String
  func ping() async throws
  func close() async
}

public actor URLSessionWebSocketConnection: WebSocketConnection {
  private let task: URLSessionWebSocketTask

  public init(url: URL, token: String) {
    var request = URLRequest(url: url)
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    let task = URLSession.shared.webSocketTask(with: request)
    self.task = task
    task.resume()
  }

  public func send(text: String) async throws {
    try await task.send(.string(text))
  }

  public func receiveText() async throws -> String {
    switch try await task.receive() {
    case .string(let text): text
    case .data:
      throw URLError(.cannotDecodeContentData)
    @unknown default:
      throw URLError(.cannotDecodeContentData)
    }
  }

  public func ping() async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      // sendPing may call its handler twice when the task is cancelled with a ping in flight.
      let resumed = OSAllocatedUnfairLock(initialState: false)
      task.sendPing { error in
        let isFirst = resumed.withLock { resumed in
          defer { resumed = true }
          return !resumed
        }
        guard isFirst else { return }
        if let error {
          continuation.resume(throwing: error)
        } else {
          continuation.resume(returning: ())
        }
      }
    }
  }

  public func close() async {
    task.cancel(with: .normalClosure, reason: nil)
  }
}
