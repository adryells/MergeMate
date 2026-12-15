import MateCore
import XCTest

@testable import MergeMate

final class ExperienceTests: XCTestCase {
  func testDemoAndHistory() {
    let repo = Demo.rows()[0]
    let stat = RunStats(repo.runs)
    XCTAssertEqual(stat.total, 24)
    XCTAssertEqual(stat.active, 2)
    XCTAssertEqual(stat.success + stat.failure, 22)
    XCTAssertEqual(stat.average!, 120, accuracy: 0.01)
    XCTAssertEqual(repo.prs.first?.groupedChecks.first?.first?.name, "Unit tests")
    XCTAssertEqual(repo.prs.first?.boardStatus, .blocked)
    XCTAssertEqual(repo.prs[1].boardStatus, .review)
    XCTAssertEqual(repo.prs[2].boardStatus, .ready)
    XCTAssertEqual(repo.prs[3].boardStatus, .draft)
    XCTAssertEqual(repo.prs[4].boardStatus, .pending)
    XCTAssertEqual(repo.runs[0].actor, "nova")
  }
  func testLinksAndGroups() throws {
    let data = Data(
      #"{"number":5,"title":"Demo","statusCheckRollup":[{"name":"lint","workflowName":"CI","detailsUrl":"https://github.com/example/app/actions/runs/4","conclusion":"FAILURE"},{"name":"lint","workflowName":"CI","detailsUrl":"https://example.org","conclusion":"SUCCESS"},{"name":"lint","workflowName":"Preview","conclusion":"SKIPPED"}]}"#
        .utf8)
    let pr = try JSONDecoder().decode(PR.self, from: data)
    XCTAssertEqual(pr.groupedChecks.count, 2)
    XCTAssertEqual(pr.groupedChecks[0].count, 2)
    XCTAssertNotNil(pr.groupedChecks[0][0].destination)
    XCTAssertNil(pr.groupedChecks[0][1].destination)
    XCTAssertEqual(pr.ci, .failed)
  }
  func testIncompletePage() async {
    do {
      _ = try await Repo.collect(3, 3) { _, _, _ in .init(total_count: 1100, items: []) }
      XCTFail()
    } catch { XCTAssertEqual(error as? Problem, .data) }
  }
  func testLanguage() {
    for value in BoardStatusValues() + Metric.allCases.map(\.rawValue)
      + AlertKind.allCases.map(\.rawValue)
    { XCTAssertNotNil(translations[value], value) }
  }
  private func BoardStatusValues() -> [String] {
    BoardTab.allCases.flatMap { $0.statuses.map(\.rawValue) }
  }
}
