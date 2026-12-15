import Foundation
import MateCore
import XCTest

@testable import MergeMate

final class Regression: XCTestCase {
  @MainActor func testRegression() async throws {
    precondition(
      repositories([" https://github.com/org/repo.git/ ", "ORG/Repo", ""]) == ["org/repo"])
    precondition(repositories(["https://github.com/org/test/pull/1?x=1"]) == ["org/test"])
    precondition(repositories(["https://github.com.example.org/org/repo"]) == nil)
    precondition(repositories((1...100).map { "org/project\($0)" })?.count == 100)
    precondition(
      valid("org/project") && !valid("org/..") && !valid("org/a;echo") && !valid("org/foo/bar"))
    for s in ["queued", "requested", "pending", "waiting", "in_progress"] {
      precondition(Phase(s).active)
    }
    precondition(Phase("COMPLETED", "SKIPPED") == .skipped && Phase("CANCELLED") == .cancelled)
    let d = JSONDecoder()
    func checkMetric(_ review: String, _ ci: String, _ state: String, _ expected: Metric?) throws {
      let data = Data(
        """
        {"headRefOid":"abcd","number":2,"title":"Test","isDraft":false,"mergeable":"MERGEABLE","mergeStateStatus":"\(state)","reviewDecision":"\(review)","statusCheckRollup":[{"state":"\(ci)"}]}
        """.utf8)
      var pr = try d.decode(PR.self, from: data)
      let policy = Data(
        """
        {"sha":"abcd","auto":false,"queued":false,"complete":true,"checks":[{"name":"check","required":true,"state":"\(ci)"}]}
        """.utf8)
      pr.policy = try d.decode(Policy.self, from: policy)
      XCTAssertEqual(pr.metric, expected)
      if let expected { precondition(pr.boardStatus == expected.status) }
      precondition(BoardTab.pulls.statuses.contains(pr.boardStatus))
    }
    try checkMetric("APPROVED", "SUCCESS", "CLEAN", .ready)
    try checkMetric("APPROVED", "PENDING", "CLEAN", nil)
    try checkMetric("APPROVED", "SUCCESS", "UNKNOWN", nil)
    try checkMetric("REVIEW_REQUIRED", "SUCCESS", "BLOCKED", .review)
    try checkMetric("REVIEW_REQUIRED", "FAILURE", "BLOCKED", .blocked)
    try checkMetric("CHANGES_REQUESTED", "SUCCESS", "BLOCKED", .blocked)
    d.dateDecodingStrategy = .iso8601
    func snapshot(_ done: Bool) throws -> Repo {
      let run = try d.decode(
        Run.self,
        from: Data(
          """
          {"actor":"other","databaseId":9,"createdAt":"2026-10-10T10:00:00Z","updatedAt":"2026-10-10T10:00:00Z","headBranch":"feat","headSha":"abc","status":"\(done ? "completed":"in_progress")","conclusion":"\(done ? "failure":"")"}
          """.utf8))
      let pr = try d.decode(
        PR.self,
        from: Data(
          """
          {"author":{"login":"mine"},"number":1,"title":"T","headRefName":"feat","headRefOid":"abc","isDraft":\(!done),"reviewDecision":"\(done ? "APPROVED":"REVIEW_REQUIRED")","statusCheckRollup":[{"context":"CI","state":"\(done ? "FAILURE":"PENDING")"}]}
          """.utf8))
      precondition(run.matches(pr))
      precondition(pr.ci == (done ? .failed : .waiting))
      return Repo(id: "org/project", runs: [run], prs: [pr], lastRun: Date(), lastPR: Date())
    }
    var h = History()
    let a = try snapshot(false)
    let b = try snapshot(true)
    precondition(a.scoped(to: "@me", me: "Mine").runs.isEmpty)
    precondition(a.scoped(to: "@me", me: "Mine").prs.count == 1)
    var requested = a
    requested.prs[0].requested = true
    requested.runs[0].triggeredBy = "third"
    let personal = requested.scoped(to: "@me", me: "third")
    precondition(personal.prs.isEmpty && personal.runs.isEmpty)
    let reviews = requested.scoped(to: "@reviews", me: "third")
    precondition(reviews.prs.count == 1 && reviews.runs.isEmpty)
    precondition(requested.scoped(to: "@me", me: "OTHER").runs.count == 1)
    precondition(a.scoped(to: "@me", me: "third").runs.isEmpty)
    precondition(a.scoped(to: "other", me: "mine").prs.isEmpty)
    precondition(a.scoped(to: "other", me: "mine").runs.count == 1)
    precondition(a.scoped(to: "*", me: "third").prs.count == 1)
    let failed = b.runs[0]
    precondition(Metric.failure.includes(failed, now: failed.updatedAt.addingTimeInterval(60)))
    precondition(!Metric.failure.includes(failed, now: failed.updatedAt.addingTimeInterval(86401)))
    let queued = try d.decode(
      Run.self,
      from: Data(
        #"{"databaseId":1,"status":"queued","createdAt":"2026-10-10T10:00:00Z","updatedAt":"2026-10-10T10:00:00Z"}"#
          .utf8))
    precondition(queued.boardStatus == .queued && failed.boardStatus == .failed)
    precondition(a.runs.first?.boardStatus == .running && b.prs.first?.boardStatus == .warning)
    let monitor = Monitor()
    for metric in Metric.allCases {
      let tab: BoardTab = metric.isPR ? .pulls : .actions
      monitor.navigate(tab, metric: metric)
      precondition(
        monitor.tab == tab && monitor.status == metric.status
          && tab.statuses.contains(metric.status))
      precondition(monitor.recentFailures == (metric == .failure))
      monitor.navigate(tab == .actions ? .pulls : .actions)
      precondition(monitor.status == nil && !monitor.recentFailures)
    }
    precondition(Metric.queue.includes(queued) && !Metric.queue.includes(failed))
    precondition(h.changes(a).isEmpty)
    precondition(Set(h.changes(b).map { $0.0 }) == [.ready, .approved])
    var restored = try d.decode(History.self, from: JSONEncoder().encode(h))
    precondition(restored.changes(b).isEmpty)
    print("Testes locais OK")
  }
}
