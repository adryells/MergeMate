import Foundation

package struct WindowRange: Codable, Equatable, Sendable {
  package init(days: Int = 3, from: Date = Date().addingTimeInterval(-604800), to: Date = Date()) {
    self.days = days
    self.from = from
    self.to = to
  }
  package var days = 3
  package var from = Date().addingTimeInterval(-7 * 86400)
  package var to = Date()
  package func bounds(now: Date = Date()) -> ClosedRange<Date> {
    if days > 0 { return now.addingTimeInterval(-Double(days) * 86400)...now }
    let calendar = Calendar.current
    let start = calendar.startOfDay(for: min(from, to))
    let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: max(from, to)))!
      .addingTimeInterval(-0.001)
    return min(start, now)...min(end, now)
  }
}
package struct RunStats {
  package let total, success, failure, active: Int
  package let average: Double?
  package init(_ runs: [Run]) {
    total = runs.count
    success = runs.filter { $0.phase == .ok }.count
    failure = runs.filter { $0.phase == .failed }.count
    active = runs.filter { $0.phase.active }.count
    let done = runs.filter { $0.phase == .ok || $0.phase == .failed }
    average =
      done.isEmpty
      ? nil
      : done.reduce(0.0) { $0 + $1.updatedAt.timeIntervalSince($1.createdAt) } / Double(done.count)
  }
}

extension Repo {
  package struct Page: Decodable, Sendable {
    package init(total_count: Int, items: [Run]) {
      self.total_count = total_count
      self.items = items
    }
    package let total_count: Int
    package let items: [Run]
  }
  // The REST API caps filtered queries at 1,000. Split dense windows before paging.
  package static func collect(
    _ start: Int, _ end: Int, load: @Sendable (Int, Int, Int) async throws -> Page
  ) async throws -> [Run] {
    try Task.checkCancellation()
    let first = try await load(start, end, 1)
    if first.total_count > 1000 {
      guard start < end else { throw Problem.data }
      let mid = start + (end - start) / 2
      let a = try await collect(mid + 1, end, load: load)
      let b = try await collect(start, mid, load: load)
      return a + b
    }
    var output = first.items
    if first.total_count > 100 {
      for page in 2...((first.total_count + 99) / 100) {
        try Task.checkCancellation()
        output += try await load(start, end, page).items
      }
    }
    guard output.count >= first.total_count else { throw Problem.data }
    return output
  }
  package func fetchRuns(window: WindowRange, now: Date) async throws -> [Run] {
    let fields = """
      {total_count:.total_count,items:[.workflow_runs[] | {databaseId:.id,workflowDatabaseId:.workflow_id,attempt:.run_attempt,workflowName:.name,displayTitle:.display_title,event:.event,headBranch:.head_branch,headSha:.head_sha,status:.status,conclusion:.conclusion,createdAt:.created_at,updatedAt:.updated_at,actor:.actor.login,triggeredBy:.triggering_actor.login}]}
      """
    let period = window.bounds(now: now)
    let live = now.addingTimeInterval(-86400)
    func inRange(_ run: Run) -> Bool { period.contains(run.createdAt) || run.createdAt >= live }
    let reusable =
      cachedWindow == window && (fullSync.map { now.timeIntervalSince($0) < 900 } ?? false)
    var result = [Int: Run]()
    if reusable { for run in runs where inRange(run) { result[run.id] = run } }
    let lower = min(live, period.lowerBound)
    let watermark = lastRun?.addingTimeInterval(-180) ?? lower
    let oldest = result.values.filter { $0.phase.active }.map(\.createdAt).min() ?? watermark
    let since = reusable ? min(now, max(lower, min(oldest, watermark))) : lower
    var spans = [since...now]
    if period.upperBound < live && since < live {
      spans = [live...now]
      if since <= period.upperBound { spans.append(since...period.upperBound) }
    }
    for span in spans {
      let data = try await Repo.collect(
        Int(span.lowerBound.timeIntervalSince1970), Int(span.upperBound.timeIntervalSince1970)
      ) { a, b, page in
        let iso = ISO8601DateFormatter()
        let range =
          iso.string(from: Date(timeIntervalSince1970: Double(a))) + ".."
          + iso.string(from: Date(timeIntervalSince1970: Double(b)))
        return try await GH.call(
          [
            "api",
            "repos/" + id + "/actions/runs?per_page=100&page=" + String(page) + "&created=" + range,
            "--jq", fields,
          ], as: Page.self)
      }
      for run in data where inRange(run) { result[run.id] = run }
    }
    return result.values.sorted { $0.updatedAt > $1.updatedAt }
  }
}

extension Check {
  package var title: String {
    [workflowName, name ?? context].compactMap { $0 }.joined(separator: " / ")
  }
  package var issue: Bool { phase == .failed || phase == .cancelled }
  package var destination: URL? {
    guard let raw = detailsUrl ?? targetUrl, let url = URL(string: raw), url.scheme == "https",
      url.host == "github.com", url.user == nil, url.password == nil
    else { return nil }
    return url
  }
}
extension PR {
  package var groupedChecks: [[Check]] {
    Dictionary(grouping: statusCheckRollup ?? [], by: { $0.title }).values.sorted { a, b in
      let score: ([Check]) -> Int = { items in
        items.contains(where: { $0.issue })
          ? 0
          : items.allSatisfy { $0.phase == .skipped }
            ? 3 : items.contains { $0.phase.active } ? 1 : 2
      }
      return score(a) == score(b) ? a[0].title < b[0].title : score(a) < score(b)
    }
  }
}
