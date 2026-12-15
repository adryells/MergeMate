import Foundation

package struct Policy: Decodable, Sendable {
  package struct Result: Decodable, Sendable {
    package let name: String
    package let required: Bool
    package let state: String?
    package let conclusion: String?
    package let url: String?
    package var phase: Phase { Phase(state, conclusion) }
  }
  package let sha: String
  package let auto, queued, complete: Bool
  package let checks: [Result]
  package var requiredOK: Bool {
    checks.filter(\.required).allSatisfy { [.ok, .skipped].contains($0.phase) }
  }
}
extension PR {
  package func classification(_ check: Check) -> Policy.Result? {
    guard let policy, policy.sha == headRefOid, !validationFailed else { return nil }
    let possible = policy.checks.filter { $0.name == (check.name ?? check.context) }
    if let url = check.detailsUrl ?? check.targetUrl,
      let exact = possible.first(where: { $0.url == url })
    {
      return exact
    }
    return policy.complete && possible.count == 1 ? possible.first : nil
  }
  package var requiredFailures: [String] {
    guard let policy, policy.sha == headRefOid, !validationFailed else { return [] }
    return policy.checks.filter { $0.required && $0.phase == .failed }.map(\.name)
  }
  package var evidence: [String] {
    var details = [String]()
    if validationFailed || policy?.complete != true {
      details.append(l("Requisitos não confirmados", "Requirements unverified"))
    }
    if reviewDecision == "CHANGES_REQUESTED" { details.append(t("Mudanças solicitadas")) }
    if mergeable == "CONFLICTING" || mergeStateStatus == "DIRTY" {
      details.append(l("Conflito de merge", "Merge conflict"))
    }
    if mergeStateStatus == "BEHIND" {
      details.append(l("Branch desatualizada", "Branch behind base"))
    }
    if let policy, !validationFailed {
      if policy.queued { details.append(l("Fila de merge", "Merge queue")) }
      if policy.auto { details.append("Auto-merge") }
      for c in policy.checks
      where c.phase == .failed || c.phase == .cancelled || (c.required && c.phase.active) {
        details.append(
          [
            c.required ? l("Obrigatório", "Required") : l("Opcional", "Optional"), c.name,
            t(c.phase.rawValue),
          ].joined(separator: " · "))
      }
    }
    if mergeStateStatus == "BLOCKED" && metric != .blocked {
      details.append(
        l("Bloqueado pelo GitHub · confirme as regras", "GitHub blocked · verify rules"))
    }
    if metric == .ready {
      details.append(l("CI verde · merge liberado pelo GitHub", "CI passed · GitHub reports clean"))
    }
    return details
  }
}
package struct Delivery: Decodable, Identifiable, Sendable {
  package let id, sha, environment, state: String
  package let date: Date
  package let author: String?
  package let number: Int?
  package var failed: Bool { ["ERROR", "FAILURE"].contains(state) }
}
extension Repo {
  func graphql<T: Decodable & Sendable>(_ fields: String, _ jq: String, _ type: T.Type) async throws
    -> T
  {
    guard valid(id) else { throw Problem.access }
    let parts = id.split(separator: "/")
    let query =
      "query{repository(owner:\"" + parts[0] + "\",name:\"" + parts[1] + "\"){" + fields + "}}"
    return try await GH.call(["api", "graphql", "-f", "query=" + query, "--jq", jq], as: type)
  }
  package func verify(_ prs: [PR]) async throws -> [String: Policy?] {
    var output = [String: Policy?]()
    for start in stride(from: 0, to: prs.count, by: 16) {
      try Task.checkCancellation()
      let fields = prs.dropFirst(start).prefix(16).map { p in
        """
        p\(p.id):pullRequest(number:\(p.id)){
        sha:headRefOid queued:isInMergeQueue autoMergeRequest{enabledAt}
        commits(last:1){nodes{commit{oid statusCheckRollup{contexts(first:100){pageInfo{hasNextPage} nodes{
        ... on CheckRun{name required:isRequired(pullRequestNumber:\(p.id)) state:status conclusion url:detailsUrl}
        ... on StatusContext{name:context required:isRequired(pullRequestNumber:\(p.id)) state url:targetUrl}
        }}}}}}}
        """
      }.joined(separator: " ")
      let query = """
        .data.repository | map_values(if .==null then null else
        .commits.nodes[0].commit as $c | $c.statusCheckRollup.contexts as $s |
        {sha:.sha,queued:.queued,auto:(.autoMergeRequest!=null),complete:(.sha==$c.oid and $s.pageInfo.hasNextPage==false), checks:($s.nodes // [])} end)
        """
      let values = try await graphql(fields, query, [String: Policy?].self)
      output.merge(values) { _, new in new }
    }
    return output
  }
  package func deployments() async throws -> [Delivery] {
    let fields = """
      deployments(first:30,orderBy:{field:CREATED_AT,direction:DESC}){nodes{
      id environment commitOid createdAt latestStatus{state createdAt}
      commit{associatedPullRequests(first:5){nodes{number author{login} mergeCommit{oid}}}}
      }}
      """
    let jq = """
      [.data.repository.deployments.nodes[] | .commitOid as $sha |
      [ .commit.associatedPullRequests.nodes[]? | select(.mergeCommit.oid==$sha) ] as $matches |
      (if ($matches|length)==1 then $matches[0] else null end) as $pr |
      {id:.id,sha:$sha,environment:(.environment // "—"),state:(.latestStatus.state // "UNKNOWN"),date:(.latestStatus.createdAt // .createdAt),number:$pr.number,author:$pr.author.login}]
      """
    return try await graphql(fields, jq, [Delivery].self)
  }
  package func currentHead(_ number: Int) async throws -> String {
    struct Head: Decodable, Sendable { let headRefOid: String }
    return try await GH.call(
      ["pr", "view", String(number), "-R", id, "--json", "headRefOid"], as: Head.self
    ).headRefOid
  }
}
