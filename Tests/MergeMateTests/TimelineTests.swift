import MateCore
import XCTest

@testable import MergeMate

final class TimelineTests: XCTestCase {
  func testLive() async throws {
    guard ProcessInfo.processInfo.environment["MERGEMATE_LIVE"] == "1" else {
      throw XCTSkip("Opt in with MERGEMATE_LIVE=1")
    }
    let me = try await GH.account()
    let defaults = UserDefaults(suiteName: "local.ghpainel.monitor")!
    let options = try JSONDecoder().decode(
      Options.self, from: XCTUnwrap(defaults.data(forKey: "options")))
    XCTAssertFalse(options.repos.isEmpty)
    for id in options.repos {
      let row = await Repo(id: id).refresh(true, me: me, deploy: true)
      XCTAssertNotNil(row.verifiedAt)
      XCTAssertNotNil(row.deliveryDate)
      print(
        "Confirmed", row.prs.filter { $0.policy?.complete == true }.count, "of", row.prs.count,
        "deployments", row.deliveries.count)
      XCTAssertNotNil(row.lastPR)
      XCTAssertNotNil(row.lastRun)
      let mine = row.scoped(to: "@me", me: me)
      XCTAssertTrue(mine.prs.allSatisfy { $0.author?.login.lowercased() == me.lowercased() })
      XCTAssertTrue(mine.runs.allSatisfy { $0.actor?.lowercased() == me.lowercased() })
      print("PRs", mine.prs.count, "runs", mine.runs.count, "issues", row.issues.count)
    }
  }
  func testPeriods() {
    let now = Date()
    for days in [1, 3, 7, 30] {
      XCTAssertEqual(
        WindowRange(days: days).bounds(now: now).lowerBound,
        now.addingTimeInterval(-Double(days) * 86400))
    }
    let day = now.addingTimeInterval(-864000)
    let span = WindowRange(days: 0, from: day, to: day).bounds(now: now)
    XCTAssertTrue(span.contains(day))
    XCTAssertFalse(span.contains(now))
  }
  func testPaging() async throws {
    let r = try JSONDecoder().decode(
      Run.self, from: Data(#"{"databaseId":1,"createdAt":0,"updatedAt":1}"#.utf8))
    let rows = try await Repo.collect(0, 1) { a, b, p in
      if a != b { return .init(total_count: 1200, items: []) }
      return .init(total_count: 600, items: Array(repeating: r, count: 100))
    }
    XCTAssertEqual(rows.count, 1200)
  }
}
