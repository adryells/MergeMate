import Foundation

package enum Language {
  package static var english = false
}
package func l(_ pt: String, _ en: String) -> String { Language.english ? en : pt }
package func t(_ key: String) -> String { Language.english ? translations[key] ?? key : key }

package enum Demo {
  package static func rows(now: Date = Date()) -> [Repo] {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .secondsSince1970
    func make<T: Decodable>(_ value: [String: Any]) -> T {
      try! decoder.decode(T.self, from: JSONSerialization.data(withJSONObject: value))
    }
    let prTitles = [
      "Polish keyboard navigation", "Add offline sync", "Update welcome screen",
      "Refresh workspace icons", "Improve search ranking", "Document the public API",
    ]
    let branches = [
      "fix/keyboard", "feat/cache", "feat/onboarding", "design/icons", "feat/search", "docs/api",
    ]
    var row = Repo(id: "orbit/studio", lastRun: now, lastPR: now)
    for i in 0..<6 {
      let time = now.addingTimeInterval(-Double(300 + i * 720)).timeIntervalSince1970
      let checks: [[String: String]] = [
        [
          "workflowName": "Quality", "name": "Unit tests", "status": "COMPLETED",
          "conclusion": i == 0 ? "FAILURE" : "SUCCESS",
        ], ["name": "Style", "status": "COMPLETED", "conclusion": "SUCCESS"],
        ["name": "Preview", "status": "COMPLETED", "conclusion": "SKIPPED"],
        [
          "name": "Build", "status": i == 4 ? "IN_PROGRESS" : "COMPLETED",
          "conclusion": i == 4 ? "" : "SUCCESS",
        ],
      ]
      var pr: PR = make([
        "number": 1042 - i, "title": prTitles[i], "author": ["login": "nova"],
        "headRefName": branches[i], "headRefOid": "demo-\(i)", "isDraft": i == 3, "updatedAt": time,
        "mergeable": "MERGEABLE", "mergeStateStatus": [0, 1, 4].contains(i) ? "BLOCKED" : "CLEAN",
        "reviewDecision": i == 1 ? "REVIEW_REQUIRED" : "APPROVED", "statusCheckRollup": checks,
      ])
      pr.policy = Policy(
        sha: "demo-\(i)", auto: false, queued: false, complete: true,
        checks: checks.map {
          Policy.Result(
            name: $0["name"]!, required: $0["name"] != "Preview", state: $0["status"],
            conclusion: $0["conclusion"], url: nil)
        })
      row.prs.append(pr)
    }
    for i in 0..<24 {
      let j = i % 6
      let time = now.timeIntervalSince1970 - Double(i * 9700 + 180)
      let run: Run = make([
        "databaseId": 4000 - i, "attempt": 1, "actor": "nova",
        "workflowName": [
          "Build macOS", "Deploy preview", "Quality", "Unit tests", "Release", "Documentation",
        ][j], "displayTitle": prTitles[j], "event": "pull_request", "headBranch": branches[j],
        "headSha": "demo-\(j)", "status": i == 0 ? "in_progress" : i == 1 ? "queued" : "completed",
        "conclusion": i < 2 ? "" : i % 9 == 2 ? "failure" : "success", "createdAt": time,
        "updatedAt": time + 120,
      ])
      row.runs.append(run)
    }
    var review: PR = make([
      "number": 1051, "title": "Review cached permissions", "author": ["login": "luna"],
      "headRefName": "perf/cache", "headRefOid": "demo-review", "isDraft": false,
      "updatedAt": now.timeIntervalSince1970, "mergeable": "MERGEABLE",
      "mergeStateStatus": "BLOCKED", "reviewDecision": "REVIEW_REQUIRED",
      "statusCheckRollup": [["name": "Build", "state": "SUCCESS"]],
    ])
    review.requested = true
    review.policy = Policy(
      sha: "demo-review", auto: false, queued: false, complete: true, checks: [])
    row.prs.append(review)
    row.verifiedAt = now
    row.deliveryDate = now
    row.deliveries = ["production", "staging", "development"].enumerated().map { i, name in
      Delivery(
        id: String(i), sha: "dc1ea19ff0", environment: name, state: i == 0 ? "FAILURE" : "SUCCESS",
        date: now.addingTimeInterval(-Double(i + 1) * 1800), author: "nova", number: 1030)
    }
    return [row]
  }
}
