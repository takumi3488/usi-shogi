#if os(macOS)
  import Foundation

  public final class ProcessTransport: USITransport, @unchecked Sendable {
    public let lines: AsyncStream<String>
    public let diagnostics: AsyncStream<String>
    public let termination: AsyncStream<Int32>
    private let lineContinuation: AsyncStream<String>.Continuation
    private let diagnosticContinuation: AsyncStream<String>.Continuation
    private let terminationContinuation: AsyncStream<Int32>.Continuation
    private let process: Process
    private let input: FileHandle
    private let output: FileHandle
    private let errorOutput: FileHandle
    private let lock = NSLock()
    private var terminationStatus: Int32?
    private var readersRemaining = 2
    private var streamsFinished = false

    public init(executableURL: URL, currentDirectoryURL: URL, arguments: [String] = []) throws {
      let linePair = AsyncStream<String>.makeStream()
      let diagnosticPair = AsyncStream<String>.makeStream()
      let terminationPair = AsyncStream<Int32>.makeStream()
      lines = linePair.stream
      diagnostics = diagnosticPair.stream
      termination = terminationPair.stream
      lineContinuation = linePair.continuation
      diagnosticContinuation = diagnosticPair.continuation
      terminationContinuation = terminationPair.continuation

      let child = Process()
      let stdin = Pipe()
      let stdout = Pipe()
      let stderr = Pipe()
      child.executableURL = executableURL
      child.currentDirectoryURL = currentDirectoryURL
      child.arguments = arguments
      child.standardInput = stdin
      child.standardOutput = stdout
      child.standardError = stderr

      process = child
      input = stdin.fileHandleForWriting
      output = stdout.fileHandleForReading
      errorOutput = stderr.fileHandleForReading
      child.terminationHandler = { [weak self] process in
        self?.recordTermination(process.terminationStatus)
      }
      try child.run()
      try? stdin.fileHandleForReading.close()
      try? stdout.fileHandleForWriting.close()
      try? stderr.fileHandleForWriting.close()

      Task.detached(priority: .utility) { [weak self] in
        guard let self else { return }
        self.read(self.output, diagnostic: false)
      }
      Task.detached(priority: .utility) { [weak self] in
        guard let self else { return }
        self.read(self.errorOutput, diagnostic: true)
      }
    }

    public func send(_ line: String) async throws {
      try write(line)
    }

    public func terminate(after gracePeriod: Duration = .seconds(2)) async {
      guard process.isRunning else { return }
      if gracePeriod > .zero { try? await Task.sleep(for: gracePeriod) }
      guard process.isRunning else { return }
      process.terminate()
    }

    private func write(_ line: String) throws {
      lock.lock()
      defer { lock.unlock() }
      guard process.isRunning else { throw USITransportError.closed }
      try input.write(contentsOf: Data((line + "\n").utf8))
    }

    private func read(_ handle: FileHandle, diagnostic: Bool) {
      var pending = Data()
      while true {
        let chunk = handle.availableData
        guard !chunk.isEmpty else { break }
        pending.append(chunk)
        while let newline = pending.firstIndex(of: 0x0A) {
          emit(pending[..<newline], diagnostic: diagnostic)
          pending.removeSubrange(...newline)
        }
      }
      if !pending.isEmpty { emit(pending, diagnostic: diagnostic) }
      try? handle.close()
      finishReader()
    }

    private func emit<Bytes: Collection>(_ data: Bytes, diagnostic: Bool)
    where Bytes.Element == UInt8 {
      var text = String(decoding: data, as: UTF8.self)
      if text.last == "\r" { text.removeLast() }
      emitText(text, diagnostic: diagnostic)
    }

    private func emitText(_ text: String, diagnostic: Bool) {
      if diagnostic { diagnosticContinuation.yield(text) } else { lineContinuation.yield(text) }
    }

    private func recordTermination(_ status: Int32) {
      lock.lock()
      terminationStatus = status
      finishIfPossible()
      lock.unlock()
    }

    private func finishReader() {
      lock.lock()
      readersRemaining -= 1
      finishIfPossible()
      lock.unlock()
    }

    private func finishIfPossible() {
      guard !streamsFinished, readersRemaining == 0, let terminationStatus else { return }
      streamsFinished = true
      terminationContinuation.yield(terminationStatus)
      lineContinuation.finish()
      diagnosticContinuation.finish()
      terminationContinuation.finish()
    }
  }
#endif
