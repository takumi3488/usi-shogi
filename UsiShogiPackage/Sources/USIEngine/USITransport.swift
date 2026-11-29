import Foundation

public enum USITransportEvent: Sendable, Equatable {
  case line(String)
  case diagnostic(String)
  case terminated(Int32)
}

public enum USITransportError: Error, Sendable {
  case closed
}

public protocol USITransport: Sendable {
  var lines: AsyncStream<String> { get }
  var diagnostics: AsyncStream<String> { get }
  var termination: AsyncStream<Int32> { get }
  func send(_ line: String) async throws
  func terminate(after gracePeriod: Duration) async
}

extension USITransport {
  public var events: AsyncStream<USITransportEvent> {
    let lines = lines
    let diagnostics = diagnostics
    let termination = termination
    return AsyncStream { continuation in
      Task {
        await withTaskGroup(of: Void.self) { group in
          group.addTask {
            for await line in lines { continuation.yield(.line(line)) }
          }
          group.addTask {
            for await diagnostic in diagnostics { continuation.yield(.diagnostic(diagnostic)) }
          }
          group.addTask {
            for await status in termination { continuation.yield(.terminated(status)) }
          }
        }
        continuation.finish()
      }
    }
  }
}

public actor InMemoryUSITransport: USITransport {
  public nonisolated let lines: AsyncStream<String>
  public nonisolated let diagnostics: AsyncStream<String>
  public nonisolated let termination: AsyncStream<Int32>
  private let lineContinuation: AsyncStream<String>.Continuation
  private let diagnosticContinuation: AsyncStream<String>.Continuation
  private let terminationContinuation: AsyncStream<Int32>.Continuation
  private var sentLines: [String] = []
  private var isClosed = false

  public init() {
    let linePair = AsyncStream<String>.makeStream()
    let diagnosticPair = AsyncStream<String>.makeStream()
    let terminationPair = AsyncStream<Int32>.makeStream()
    lines = linePair.stream
    diagnostics = diagnosticPair.stream
    termination = terminationPair.stream
    lineContinuation = linePair.continuation
    diagnosticContinuation = diagnosticPair.continuation
    terminationContinuation = terminationPair.continuation
  }

  public func send(_ line: String) async throws {
    guard !isClosed else { throw USITransportError.closed }
    sentLines.append(line)
  }

  public func sent() -> [String] { sentLines }

  public func emitLine(_ line: String) {
    guard !isClosed else { return }
    lineContinuation.yield(line)
  }

  public func emitDiagnostic(_ text: String) {
    guard !isClosed else { return }
    diagnosticContinuation.yield(text)
  }

  public func terminate(after gracePeriod: Duration = .zero) async {
    guard !isClosed else { return }
    isClosed = true
    terminationContinuation.yield(0)
    lineContinuation.finish()
    diagnosticContinuation.finish()
    terminationContinuation.finish()
  }
}
