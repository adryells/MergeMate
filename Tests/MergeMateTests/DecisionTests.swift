import MateCore
import XCTest

@testable import MergeMate

final class DecisionTests: XCTestCase {
  func sample(
    _ phase: String = "FAILURE", required: Bool = true, queue: Bool = false, auto: Bool = false,
    complete: Bool = true, sha: String = "abc"
  ) throws -> Repo {
    let decoder = JSONDecoder()
    var pr = try decoder.decode(
      PR.self,
      from: Data(
        """
        {"author":{"login":"nova"},"headRefOid":"abc","headRefName":"work","number":4,"title":"private title","mergeable":"MERGEABLE","mergeStateStatus":"CLEAN","isDraft":false,"reviewDecision":"APPROVED","statusCheckRollup":[{"name":"build","state":"\(phase)"}]}
        """.utf8))
    pr.policy = try decoder.decode(
      Policy.self,
      from: Data(
        """
        {"sha":"\(sha)","queued":\(queue),"auto":\(auto),"complete":\(complete),"checks":[{"required":\(required),"name":"build","state":"\(phase)"}]}
        """.utf8))
    return Repo(id: "example/project", prs: [pr], lastRun: Date(), lastPR: Date())
  }
  func testFailedVsCancelled() throws {
    XCTAssertEqual(try sample().decisions().first?.kind, .fix)
    XCTAssertEqual(try sample(required: false).prs.first?.boardStatus, .warning)
    XCTAssertEqual(try sample("CANCELLED").prs.first?.boardStatus, .cancelled)
    XCTAssertEqual(try sample("FAILURE", required: false).decisions().first?.actionable, false)
  }
  func testNeverGuessReady() throws {
    XCTAssertEqual(try sample("SUCCESS").decisions().first?.kind, .ready)
    for r in try [
      sample("SUCCESS", queue: true), sample("SUCCESS", auto: true),
      sample("SUCCESS", complete: false), sample("SUCCESS", sha: "other"),
    ] {
      XCTAssertFalse(r.decisions().contains { $0.kind == .ready })
    }
    XCTAssertFalse(
      try sample("SUCCESS").decisions(now: Date().addingTimeInterval(301)).contains {
        $0.actionable
      })
  }
  func testNoDuplicateDecisions() throws {
    var r = try sample()
    let decoder = JSONDecoder()
    for i in 1...3 {
      let raw = Data(
        """
        {"databaseId":\(i),"workflowName":"CI","actor":"nova","event":"pull_request","headBranch":"work","headSha":"\(i==1 ? "old":"abc")","createdAt":0,"updatedAt":1,"conclusion":"failure"}
        """.utf8)
      r.runs.append(try decoder.decode(Run.self, from: raw))
    }
    let cards = r.decisions(now: Date(timeIntervalSinceReferenceDate: 5))
    XCTAssertEqual(cards.count, 1)
    XCTAssertFalse(cards[0].context.contains("private title"))
    XCTAssertTrue(cards[0].context.contains("abc"))
  }
  func testSnoozeAndBridge() throws {
    let card = try XCTUnwrap(sample().decisions().first)
    var rules = RuleBook()
    rules.paused[card.key] = Date().addingTimeInterval(3600)
    XCTAssertTrue(rules.hidden(card))
    let ready = try XCTUnwrap(sample("SUCCESS").decisions().first)
    XCTAssertFalse(rules.hidden(ready))
    XCTAssertFalse(
      Bridge.accept(
        .init(
          id: "../../other", repo: "orbit/cli", agent: "Codex", state: "failed", pr: nil,
          updated: Date())))
    XCTAssertTrue(
      Bridge.accept(
        .init(
          id: "task1", repo: "orbit/cli", agent: "Codex", state: "failed", pr: nil, updated: Date())
      ))
  }
  func testDeliveryScope() throws {
    let repo = Demo.rows()[0]
    XCTAssertEqual(repo.scoped(to: "@me", me: "nobody").deliveries.count, 0)
    XCTAssertEqual(repo.scoped(to: "@me", me: "nova").deliveries.count, 3)
    XCTAssertEqual(repo.decisions().filter { $0.kind == .deploy }.count, 1)
  }
  func testSkin() throws {
    XCTAssertThrowsError(
      try RobotSkin.read(Data(#"{"name":"Demo","accent":"bad","shell":"112233"}"#.utf8)))
    XCTAssertNoThrow(
      try RobotSkin.read(Data(#"{"name":"Demo","accent":"c0ffee","shell":"112233"}"#.utf8)))
  }
}
