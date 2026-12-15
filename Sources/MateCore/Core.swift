import Foundation

package enum Problem: String, Error {
  case missing = "Instale o GitHub CLI com brew install gh e reabra o painel."
  case auth = "Sessão inválida. Execute gh auth login -h github.com no Terminal."
  case access = "Confira OWNER/REPO, permissões de leitura e autorização SSO."
  case network = "Sem conexão ou tempo esgotado. Verifique a rede e a VPN."
  case limit = "Limite da API atingido. Aguarde antes de atualizar."
  case data = "Dados incompletos. Atualize o gh e tente novamente."
}

package func valid(_ repo: String) -> Bool {
  repo.range(
    of: #"^[a-zA-Z0-9][a-zA-Z0-9-]{0,38}/[a-zA-Z0-9_.-]{1,100}$"#, options: .regularExpression)
    != nil && ![".", ".."].contains(String(repo.split(separator: "/").last ?? ""))
}

package func repositoryName(_ input: String) -> String? {
  var name = input.trimmingCharacters(in: .whitespacesAndNewlines)
  if name.contains("://") {
    guard let url = URLComponents(string: name), url.scheme?.lowercased() == "https",
      url.host?.lowercased() == "github.com", url.user == nil, url.password == nil, url.port == nil
    else { return nil }
    let parts = url.path.split(separator: "/")
    guard parts.count >= 2 else { return nil }
    name = parts.prefix(2).joined(separator: "/")
  }
  if name.hasSuffix(".git") { name.removeLast(4) }
  return valid(name) ? name : nil
}

package func repositories(_ inputs: [String]) -> [String]? {
  var seen = Set<String>()
  var result = [String]()
  for input in inputs where !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
    guard let name = repositoryName(input) else { return nil }
    if seen.insert(name.lowercased()).inserted { result.append(name) }
  }
  return result.isEmpty ? nil : result
}

package enum Phase: String, Codable {
  case waiting = "Aguardando"
  case running = "Rodando"
  case ok = "Sucesso"
  case failed = "Falha"
  case cancelled = "Cancelado"
  case skipped = "Ignorado"
  case unknown = "Sem dados"
  package init(_ status: String?, _ conclusion: String? = nil) {
    switch (conclusion?.isEmpty == false ? conclusion : status)?.lowercased() {
    case "queued", "requested", "waiting", "pending", "expected": self = .waiting
    case "in_progress": self = .running
    case "success": self = .ok
    case "failure", "error", "timed_out", "action_required", "startup_failure", "stale":
      self = .failed
    case "cancelled", "canceled": self = .cancelled
    case "neutral", "skipped": self = .skipped
    default: self = .unknown
    }
  }
  package var active: Bool { self == .waiting || self == .running }
}

package struct Check: Decodable, Sendable {
  package let workflowName, detailsUrl, targetUrl: String?
  package let name, context, status, state, conclusion: String?
  package var phase: Phase { Phase(status ?? state, conclusion) }
  package var label: String { "\(name ?? context ?? "Check") · \(t(phase.rawValue))" }
}

package struct Run: Decodable, Identifiable, Sendable {
  package let workflowDatabaseId: Int?
  package let databaseId: Int, attempt: Int?, workflowName, displayTitle, event, headBranch,
    headSha,
    status, conclusion: String?
  package let createdAt: Date, updatedAt: Date
  package var actor, triggeredBy: String?
  package var jobs: [Check]?
  package var id: Int { databaseId }
  package var phase: Phase { Phase(status, conclusion) }
  package func matches(_ pr: PR) -> Bool {
    headSha?.isEmpty == false && headSha == pr.headRefOid && headBranch != nil
      && headBranch == pr.headRefName
  }
  package var summary: String {
    guard let jobs, !jobs.isEmpty else { return t("Jobs indisponíveis") }
    let done = jobs.filter { $0.status?.lowercased() == "completed" }.count
    return
      ([
        l(
          "\(done) de \(jobs.count) jobs conhecidos concluídos",
          "\(done) of \(jobs.count) known jobs completed")
      ]
      + jobs.filter { $0.phase == .running || $0.phase == .failed }.map(\.label)).joined(
        separator: "\n")
  }
}

package struct PR: Decodable, Identifiable, Sendable {
  package var policy: Policy?
  package var validationFailed = false
  package let updatedAt: Date?
  package let number: Int, title: String, headRefName, headRefOid, reviewDecision: String?,
    isDraft: Bool?,
    statusCheckRollup: [Check]?
  package let mergeStateStatus, mergeable: String?
  package let author: GH.Account?
  package var requested = false
  enum CodingKeys: String, CodingKey {
    case updatedAt, mergeStateStatus, mergeable, author, number, title, headRefName, headRefOid,
      reviewDecision, isDraft, statusCheckRollup
  }
  package var id: Int { number }
  package var review: String {
    switch reviewDecision {
    case "APPROVED": return "Aprovado"
    case "CHANGES_REQUESTED": return "Mudanças solicitadas"
    case "REVIEW_REQUIRED": return "Revisão necessária"
    default: return "Sem decisão registrada"
    }
  }
  package var ci: Phase {
    let phases = statusCheckRollup?.map(\.phase) ?? []
    return [Phase.failed, .cancelled, .running, .waiting, .unknown, .ok, .skipped].first(
      where: phases.contains) ?? .unknown
  }
  package var attention: Bool { requested || reviewDecision != "APPROVED" || ci != .ok }
}

package struct Repo: Identifiable, Sendable {
  package init(
    id: String, runs: [Run] = [], prs: [PR] = [], lastRun: Date? = nil, lastPR: Date? = nil
  ) {
    self.id = id
    self.runs = runs
    self.prs = prs
    self.lastRun = lastRun
    self.lastPR = lastPR
  }
  package var linkedBranches = Set<String>()
  package var newerDeliveryIDs = Set<String>()
  package var deliveries = [Delivery]()
  package var verifiedAt: Date?
  package var deliveryDate: Date?
  package var stalePR = false
  package var staleRuns = false
  package var overdueSources: Bool { stalePR || staleRuns }

  package let id: String
  package var runs = [Run](), prs = [PR]()
  package var cachedWindow: WindowRange?
  package var fullSync: Date?
  package var lastRun: Date?, lastPR: Date?, issues = [String]()
  package struct Jobs: Decodable, Sendable { let jobs: [Check] }
  package func scoped(to user: String, me: String) -> Repo {
    if user == "*" { return self }
    let login = (user == "@me" ? me : user).lowercased()
    var copy = self
    copy.linkedBranches = Set(prs.compactMap(\.headRefName))
    var env = Set<String>()
    for d in deliveries where !env.insert(d.environment).inserted {
      copy.newerDeliveryIDs.insert(d.id)
    }
    // Links to PRs and reruns are metadata, never evidence of authorship.
    copy.prs =
      user == "@reviews"
      ? prs.filter(\.requested)
      : prs.filter {
        !login.isEmpty && $0.author?.login.lowercased() == login
      }
    copy.deliveries = deliveries.filter { $0.author?.lowercased() == login && !login.isEmpty }
    copy.runs = runs.filter { !login.isEmpty && $0.actor?.lowercased() == login }
    return copy
  }
  package func fetchPRs(_ include: Bool) async throws -> [PR] {
    let args = [
      "pr", "list", "-R", id, "--state", "open", "--limit", "30", "--json",
      "updatedAt,mergeStateStatus,mergeable,author,number,title,headRefName,headRefOid,reviewDecision,isDraft,statusCheckRollup",
    ]
    var rows = try await GH.call(args, as: [PR].self)
    if rows.count == 30 {
      for own in try await GH.call(args + ["--author", "@me"], as: [PR].self)
      where !rows.contains(where: { $0.id == own.id }) { rows.append(own) }
    }
    if include {
      for var pr in try await GH.call(args + ["--search", "review-requested:@me"], as: [PR].self) {
        if let index = rows.firstIndex(where: { $0.id == pr.id }) {
          rows[index].requested = true
        } else {
          pr.requested = true
          rows.append(pr)
        }
      }
    }
    return rows
  }
  package func refresh(
    _ include: Bool, me: String, window: WindowRange = WindowRange(), deploy: Bool = false
  ) async -> Repo {
    var next = self
    next.issues = []
    next.stalePR = false
    next.staleRuns = false
    let started = Date()
    async let actions = fetchRuns(window: window, now: started)
    do {
      next.prs = try await fetchPRs(include)
      do {
        let evidence = try await verify(next.prs)
        for i in next.prs.indices {
          let entry = evidence["p" + String(next.prs[i].id)] ?? nil
          if let entry, entry.sha == next.prs[i].headRefOid {
            next.prs[i].policy = entry
          } else {
            next.prs[i].validationFailed = true
          }
        }
        next.verifiedAt = Date()
      } catch {
        next.issues.append("Checks · " + message(error))
        next.verifiedAt = nil
      }
      next.lastPR = Date()
      try Task.checkCancellation()
    } catch {
      next.stalePR = true
      next.verifiedAt = nil
      for i in next.prs.indices { next.prs[i].validationFailed = true }
      next.issues.append("PRs · " + message(error))
    }
    do {
      next.runs = try await actions
      next.lastRun = started
      if cachedWindow != window || started.timeIntervalSince(fullSync ?? .distantPast) >= 900 {
        next.fullSync = started
      }
      next.cachedWindow = window
      let previous = Dictionary(uniqueKeysWithValues: runs.map { ($0.id, $0) })
      var count = 0
      let personal = Set(next.scoped(to: "@me", me: me).runs.map(\.id))
      let order = next.runs.indices.sorted { a, b in
        let x = next.runs[a]
        let y = next.runs[b]
        if x.phase.active != y.phase.active { return x.phase.active }
        return personal.contains(x.id) && !personal.contains(y.id)
      }
      for i in order {
        if Task.isCancelled { break }
        let run = next.runs[i]
        if !run.phase.active,
          let old = previous[run.id], old.attempt == run.attempt, old.phase == run.phase,
          old.jobs != nil
        {
          next.runs[i].jobs = old.jobs
        } else if count < 4 && personal.contains(run.id)
          && (run.phase.active
            || (run.phase == .failed && run.updatedAt.timeIntervalSinceNow > -86400))
        {
          count += 1
          do {
            next.runs[i].jobs = try await GH.call(
              ["run", "view", String(run.id), "-R", id, "--json", "jobs"], as: Jobs.self
            ).jobs
          } catch {
            next.issues.append("Jobs #\(run.id) · " + message(error))
            break
          }
        }
      }
    } catch {
      next.staleRuns = true
      next.issues.append("Actions · " + message(error))
    }
    if deploy && !Task.isCancelled {
      do {
        next.deliveries = try await deployments()
        next.deliveryDate = Date()
      } catch {
        next.deliveryDate = nil
        next.issues.append("Deploy · " + message(error))
      }
    } else {
      next.deliveries = []
      next.deliveryDate = nil
    }
    return next
  }
}
package func message(_ error: Error) -> String { t((error as? Problem ?? .data).rawValue) }

package enum Metric: String, CaseIterable {
  case blocked = "Requisito falhou"
  case review = "Revisão pendente"
  case ready = "Pronto para merge"
  case queue = "Na fila"
  case failure = "Falhas · 24 h"
  package var isPR: Bool { self != .queue && self != .failure }
  package func includes(_ run: Run, now: Date = Date()) -> Bool {
    switch self {
    case .queue: return run.status?.lowercased() == "queued"
    case .failure: return run.phase == .failed && now.timeIntervalSince(run.updatedAt) < 86400
    default: return false
    }
  }
}
extension PR {
  package var metric: Metric? {
    if reviewDecision == "CHANGES_REQUESTED" || mergeable == "CONFLICTING"
      || mergeStateStatus == "DIRTY" || requiredFailures.count > 0
    {
      return .blocked
    }
    guard isDraft == false, mergeable == "MERGEABLE", let policy, policy.sha == headRefOid,
      !validationFailed, !policy.queued, !policy.auto,
      policy.complete, policy.requiredOK, ci != .unknown
    else { return nil }
    if reviewDecision == "REVIEW_REQUIRED" && ci == .ok { return .review }
    if mergeStateStatus == "CLEAN"
      && (reviewDecision == "APPROVED" || (reviewDecision ?? "").isEmpty) && ci == .ok
    {
      return .ready
    }
    return nil
  }
}

package enum BoardTab: String, CaseIterable {
  case now = "Agora"
  case deliveries = "Entregas"
  case agents = "Agentes"
  case insights = "Insights"
  case actions = "Actions"
  case pulls = "Pull Requests"
  package var statuses: [BoardStatus] {
    switch self {
    case .now, .agents, .deliveries, .insights: return []
    case .actions:
      return [.running, .queued, .waiting, .failed, .success, .cancelled, .skipped, .unknown]
    case .pulls:
      return [
        .blocked, .pending, .review, .ready, .draft, .restricted, .warning, .cancelled, .noChecks,
        .undecided,
      ]
    }
  }
}
package enum BoardStatus: String {
  case running = "Rodando"
  case queued = "Na fila"
  case waiting = "Aguardando"
  case failed = "Falhas"
  case success = "Sucesso"
  case cancelled = "Canceladas"
  case skipped = "Ignoradas"
  case unknown = "Sem dados"
  case warning = "Avisos"
  case blocked = "Com falha"
  case pending = "CI pendente"
  case review = "Revisão"
  case ready = "Para merge"
  case draft = "Rascunhos"
  case restricted = "Bloqueados"
  case noChecks = "Sem checks"
  case undecided = "Indefinidos"
}
extension Run {
  package var boardStatus: BoardStatus {
    switch phase {
    case .running: return .running
    case .waiting: return Metric.queue.includes(self) ? .queued : .waiting
    case .failed: return .failed
    case .ok: return .success
    case .cancelled: return .cancelled
    case .skipped: return .skipped
    case .unknown: return .unknown
    }
  }
}
extension PR {
  package var boardStatus: BoardStatus {
    switch metric {
    case .blocked: return .blocked
    case .ready: return .ready
    case .review: return .review
    default: break
    }
    if isDraft == true { return .draft }
    if ci.active { return .pending }
    if ci == .cancelled { return .cancelled }
    if ci == .failed { return .warning }
    if metric == .review { return .review }
    if ["BLOCKED", "BEHIND"].contains(mergeStateStatus ?? "") { return .restricted }
    if statusCheckRollup?.isEmpty == true { return .noChecks }
    return .undecided
  }
}
extension Metric {
  package var status: BoardStatus {
    switch self {
    case .blocked: return .blocked
    case .review: return .review
    case .ready: return .ready
    case .queue: return .queued
    case .failure: return .failed
    }
  }
}
