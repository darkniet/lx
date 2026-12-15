import Foundation

/// Runs a script or tool off the main thread with a time limit and collects its output.
enum ProcessRunner {
  struct Result: Sendable {
    var status: Int32
    var stdout: String
    var stderr: String
    var timedOut = false
  }

  /// Runs `arguments` through `/usr/bin/env`, so a script's shebang works, with Homebrew's
  /// and `~/.local/bin` added to PATH. Cancelling the calling task terminates the process.
  static func run(_ arguments: [String], timeout: Double = 10) async -> Result {
    let job = Job(arguments)
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
          continuation.resume(returning: job.run(timeout: timeout))
        }
      }
    } onCancel: {
      job.terminate()
    }
  }

  static let environment: [String: String] = {
    var env = ProcessInfo.processInfo.environment
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let extra = ["\(home)/.local/bin", "/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin"]
    env["PATH"] = (extra + [env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]).joined(separator: ":")
    return env
  }()
}

/// One process run; the lock guards against terminating it before it was launched.
/// `Process` makes the child the leader of its own process group, so signals go to the
/// group: whatever a script started goes with it.
private final class Job: @unchecked Sendable {
  private let process = Process()
  private let lock = NSLock()
  private var launched = false
  private var cancelled = false
  private var finished = false

  init(_ arguments: [String]) {
    if let path = arguments.first, path.hasPrefix("/"), path.contains("=") {
      // `env` would take a path like `a=b.sh` for a variable and run the next argument.
      process.executableURL = URL(fileURLWithPath: path)
      process.arguments = Array(arguments.dropFirst())
    } else {
      process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
      process.arguments = arguments
    }
    process.environment = ProcessRunner.environment
    process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
    process.standardInput = FileHandle.nullDevice
  }

  func terminate() {
    lock.lock()
    defer { lock.unlock() }
    cancelled = true
    if launched && !finished { signal(SIGTERM) }
  }

  private func signal(_ sig: Int32) {
    kill(-process.processIdentifier, sig)
  }

  func run(timeout: Double) -> ProcessRunner.Result {
    let out = Pipe()
    let err = Pipe()
    process.standardOutput = out
    process.standardError = err
    let exited = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in exited.signal() }
    lock.lock()
    if cancelled {
      lock.unlock()
      return .init(status: -1, stdout: "", stderr: "cancelled")
    }
    do {
      try process.run()
      launched = true
      lock.unlock()
    } catch {
      lock.unlock()
      return .init(status: -1, stdout: "", stderr: error.localizedDescription)
    }

    // Both pipes are drained at once, so a chatty stderr cannot block the process.
    let stdout = Collector(out.fileHandleForReading)
    let stderr = Collector(err.fileHandleForReading)

    var timedOut = false
    if exited.wait(timeout: .now() + timeout) == .timedOut {
      timedOut = true
      signal(SIGTERM)
      if exited.wait(timeout: .now() + 1) == .timedOut {
        signal(SIGKILL)
        exited.wait()
      }
    }
    lock.lock()
    finished = true
    lock.unlock()
    // The rest of the output, unless something it left running holds the pipes open.
    let rest = DispatchTime.now() + 0.5
    return .init(
      status: process.terminationStatus,
      stdout: String(decoding: stdout.data(by: rest), as: UTF8.self),
      stderr: String(decoding: stderr.data(by: rest), as: UTF8.self), timedOut: timedOut)
  }
}

/// Reads a pipe in the background until end of file.
private final class Collector: @unchecked Sendable {
  private let handle: FileHandle
  private let lock = NSLock()
  private let ended = DispatchSemaphore(value: 0)
  private var collected = Data()
  private var done = false

  init(_ handle: FileHandle) {
    self.handle = handle
    handle.readabilityHandler = { [weak self] handle in
      let chunk = handle.availableData
      self?.take(chunk)
    }
  }

  private func take(_ chunk: Data) {
    lock.lock()
    defer { lock.unlock() }
    guard !done else { return }
    if chunk.isEmpty {
      finish()
      ended.signal()
    } else {
      collected.append(chunk)
    }
  }

  private func finish() {
    done = true
    handle.readabilityHandler = nil
  }

  /// What was read by end of file, or by `deadline`, when reading stops.
  func data(by deadline: DispatchTime) -> Data {
    _ = ended.wait(timeout: deadline)
    lock.lock()
    defer { lock.unlock() }
    if !done { finish() }
    return collected
  }
}
