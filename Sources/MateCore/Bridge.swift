import Foundation

package enum Bridge {
  package static var directory: URL {
    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      ".mergemate/events", isDirectory: true)
  }
  package static let states = ["running", "needs_input", "failed", "done", "closed"]
  package static func accept(_ task: AgentTask) -> Bool {
    valid(task.repo) && states.contains(task.state) && (task.pr ?? 1) > 0
      && [task.id, task.agent].allSatisfy {
        $0.range(of: "^[A-Za-z0-9_-]{1,48}$", options: .regularExpression) != nil
      }
  }
  package static func write(_ task: AgentTask) throws {
    guard accept(task) else { throw Problem.data }
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let file = task.agent + "." + task.id + ".json"
    try encoder.encode(task).write(to: directory.appendingPathComponent(file), options: .atomic)
  }
  package static func tasks(repos: [String]) -> [AgentTask] {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let files =
      (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil))
      ?? []
    return files.prefix(500).compactMap { url in
      guard url.pathExtension == "json",
        let attr = try? url.resourceValues(forKeys: [
          .isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey,
        ]), attr.isRegularFile == true, attr.isSymbolicLink != true, (attr.fileSize ?? 0) < 8192,
        let data = try? Data(contentsOf: url),
        let row = try? decoder.decode(AgentTask.self, from: data), accept(row),
        repos.contains(row.repo), row.state != "closed"
      else { return nil }
      return row
    }.sorted { $0.updated > $1.updated }
  }
}
