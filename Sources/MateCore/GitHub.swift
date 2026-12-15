import Foundation

package enum GH {
  package static let path =
    (["/opt/homebrew/bin", "/usr/local/bin"]
    + (ProcessInfo.processInfo.environment["PATH"] ?? "").components(separatedBy: ":").filter {
      $0.hasPrefix("/")
    }).map { $0 + "/gh" }.first { FileManager.default.isExecutableFile(atPath: $0) }

  package static func call<T: Decodable & Sendable>(_ args: [String], as: T.Type) async throws -> T
  {
    try await Task.detached(priority: .utility) {
      guard let path else { throw Problem.missing }
      let p = Process()
      let pipe = Pipe()
      p.executableURL = URL(fileURLWithPath: path)
      p.arguments = args
      p.currentDirectoryURL = URL(fileURLWithPath: "/")
      var env = ProcessInfo.processInfo.environment
      for key in env.keys where key.hasPrefix("GH_") || key.hasPrefix("GITHUB_") {
        env.removeValue(forKey: key)
      }
      env["GH_PROMPT_DISABLED"] = "1"
      env["GH_NO_UPDATE_NOTIFIER"] = "1"
      env["GH_HOST"] = "github.com"
      p.environment = env
      p.standardInput = FileHandle.nullDevice
      p.standardOutput = pipe
      p.standardError = pipe
      do { try p.run() } catch { throw Problem.missing }
      let timeout = DispatchWorkItem { if p.isRunning { p.terminate() } }
      DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: timeout)
      defer { timeout.cancel() }
      let data = pipe.fileHandleForReading.readDataToEndOfFile()
      p.waitUntilExit()
      if p.terminationStatus != 0 {
        let msg = String(decoding: data, as: UTF8.self).lowercased()
        if ["rate limit", "rate_limit", "429"].contains(where: msg.contains) {
          throw Problem.limit
        }
        if ["401", "bad credentials", "auth login", "invalid token", "not logged"].contains(
          where: msg.contains)
        {
          throw Problem.auth
        }
        if [
          "403", "404", "could not resolve", "forbidden", "permission", "resource not accessible",
          "saml",
        ].contains(where: msg.contains) {
          throw Problem.access
        }
        if ["unknown flag", "unknown json", "unknown command", "invalid status"].contains(
          where: msg.contains)
        {
          throw Problem.data
        }
        throw Problem.network
      }
      let decoder = JSONDecoder()
      decoder.dateDecodingStrategy = .iso8601
      guard let value = try? decoder.decode(T.self, from: data) else { throw Problem.data }
      return value
    }.value
  }
  package struct Account: Decodable, Sendable { package let login: String }
  package static func account() async throws -> String {
    try await call(["api", "user", "--jq", "{login: .login}"], as: Account.self).login
  }
}
