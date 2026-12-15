import CryptoKit
import MateCore
import SwiftUI
import UserNotifications

enum Behavior: String, CaseIterable, Codable {
  case companion = "Companion"
  case focus = "Focus"
  case silent = "Silent"
  case productivity = "Productivity"
  case away = "Away"
}
struct RuleBook: Codable {
  var automations = [LocalRule]()
  func effect(_ d: Decision) -> LocalRule.Effect? {
    automations.first { ($0.repository.isEmpty || $0.repository == d.repo) && $0.signal == d.kind }?
      .effect
  }
  var mode = Behavior.companion
  var deploy = false
  var bridge = false
  var hours = 4
  var ignore = ""
  var favorites = Set<String>()
  var following = [String: String]()
  var paused = [String: Date]()
  var quietUntil = Date.distantPast
  var decisionAlerts = false
  var skin: RobotSkin?
  static func load() -> Self {
    UserDefaults.standard.data(forKey: "rules").flatMap {
      try? JSONDecoder().decode(Self.self, from: $0)
    } ?? Self()
  }
  var ignored: Set<String> {
    Set(ignore.lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
  }
  func hidden(_ d: Decision) -> Bool {
    effect(d) == .mute || (paused[d.id] ?? .distantPast) > Date()
      || (paused[d.key] ?? .distantPast) > Date()
  }
}
struct RobotSkin: Codable {
  let name: String
  let shell, accent: String
  static func read(_ data: Data) throws -> Self {
    let skin = try JSONDecoder().decode(Self.self, from: data)
    guard skin.name.count <= 40,
      [skin.shell, skin.accent].allSatisfy({ $0.count == 6 && UInt32($0, radix: 16) != nil })
    else { throw Problem.data }
    return skin
  }
  func color(_ raw: String) -> Color {
    let n = UInt32(raw, radix: 16) ?? 0
    return Color(
      red: Double(n >> 16) / 255, green: Double((n >> 8) & 255) / 255, blue: Double(n & 255) / 255)
  }
}
extension Decision {
  var key: String {
    SHA256.hash(data: Data(fingerprint.utf8)).map { String(format: "%02x", $0) }.joined()
  }
  var tint: Color {
    switch kind {
    case .fix, .workflow, .deploy: return .red
    case .ready: return .mint
    case .review, .verify: return .orange
    case .agent: return .purple
    case .waiting: return .secondary
    }
  }
}
extension Monitor {
  var scopes: [Repo] {
    if user == "@favorites" || user == "@agents" {
      return rows.map { source in
        var r = source
        r.prs = source.prs.filter { pr in
          let key = source.id + "/pull/" + String(pr.id)
          return user == "@favorites"
            ? rules.favorites.contains(key)
            : rules.following[key] != nil
              || tasks.contains { $0.repo == source.id && $0.pr == pr.id }
        }
        r.runs = source.runs.filter { run in
          user == "@favorites"
            ? rules.favorites.contains(source.id + "/actions/runs/" + String(run.id))
            : r.prs.contains(where: run.matches)
        }
        r.deliveries = []
        return r
      }
    }
    return rows.map { $0.scoped(to: user, me: me) }
  }
  var tasks: [AgentTask] {
    if demo {
      return [
        AgentTask(
          id: "cache-index", repo: "orbit/studio", agent: "Codex", state: "needs_input", pr: 1041,
          updated: Date())
      ]
    }
    return externalTasks
  }
  var agentCards: [Decision] {
    var linked = Set<String>()
    var result = [Decision]()
    for task in tasks where filter.isEmpty || task.repo == filter {
      if let row = rows.first(where: { $0.id == task.repo }) {
        let card = task.card(row)
        if task.pr == nil || linked.insert(card.id).inserted { result.append(card) }
      }
    }
    for row in rows where filter.isEmpty || row.id == filter {
      for card in row.decisions() where rules.following[card.id] != nil && !linked.contains(card.id)
      { result.append(card) }
    }
    return result
  }
  var decisions: [Decision] {
    let source =
      user == "@agents"
      ? agentCards : selected.flatMap { $0.decisions(ignored: rules.ignored, hours: rules.hours) }
    return source.filter { $0.actionable && !rules.hidden($0) }.sorted {
      if $0.priority != $1.priority { return $0.priority < $1.priority }
      return $0.date > $1.date
    }
  }
  var quiet: Bool {
    privacy || sleeping || rules.mode == .silent || rules.mode == .away || rules.quietUntil > Date()
  }
  func pause(_ item: Decision, permanent: Bool) {
    rules.paused[permanent ? item.id : item.key] =
      permanent ? .distantFuture : Date().addingTimeInterval(3600)
  }
  func toggleStar(_ id: String) {
    if rules.favorites.contains(id) {
      rules.favorites.remove(id)
    } else {
      rules.favorites.insert(id)
    }
  }
  func report() {
    guard !privacy else { return }
    let count = decisions.count
    digest =
      l("Enquanto você estava fora", "While you were away") + " · " + String(eventsSince) + " "
      + l("mudanças", "changes") + " · " + String(count) + " " + l("pendências", "pending")
    eventsSince = 0
    lastDigest = Date()
    if !quiet { say(digest) }
  }
  func scan(_ repo: Repo) async {
    let personal = repo.scoped(to: "@me", me: me)
    let all = personal.decisions(ignored: rules.ignored, hours: rules.hours)
    let current = Set(all.filter(\.actionable).map(\.key))
    guard !personal.overdueSources else { return }
    let before = seenDecisions[repo.id]
    seenDecisions[repo.id] = current
    guard let before else { return }
    for item in all where item.actionable && !before.contains(item.key) && !rules.hidden(item) {
      eventsSince += 1
      guard !quiet && rules.mode != .productivity else { continue }
      if item.kind == .ready { react(.approved) }
      if item.priority == 0 { react(.failure) }
      let body = item.reason + " · " + item.repo + (item.number.map { " #" + String($0) } ?? "")
      if rules.mode == .focus || rules.decisionAlerts || item.kind == .deploy || item.kind == .ready
      {
        say(body)
      }
      if rules.decisionAlerts || rules.effect(item) == .notify {
        let content = UNMutableNotificationContent()
        content.title = "MergeMate"
        content.body = body
        content.sound = look.sound ? .default : nil
        try? await UNUserNotificationCenter.current().add(
          .init(identifier: item.key, content: content, trigger: nil))
      }
    }
  }
}

extension Monitor {
  func explanation(_ item: Decision) -> String {
    if item.kind == .agent || tab == .agents || user == "@agents" {
      return l("Tarefa acompanhada explicitamente.", "Explicitly tracked task.")
    }
    if user == "@reviews" { return l("Sua revisão foi solicitada.", "You were asked to review.") }
    if user == "@favorites" { return l("Você marcou este item.", "You starred this item.") }
    if user == "*" { return l("Escopo de equipe.", "Team scope.") }
    let owner = user == "@me" ? me : user
    return
      (item.number == nil
      ? l("Execução iniciada por ", "Run started by ") : l("PR de ", "PR authored by ")) + "@"
      + owner
  }
}

struct LocalRule: Codable, Identifiable {
  var id = UUID()
  var repository: String
  var signal: Decision.Kind
  var effect: Effect
  enum Effect: String, CaseIterable, Codable {
    case highlight, mute, notify
    var label: String {
      switch self {
      case .highlight: return l("Destacar", "Highlight")
      case .mute: return l("Silenciar e ocultar de Agora", "Mute and hide from Now")
      case .notify: return l("Notificar mudança pessoal", "Notify personal change")
      }
    }
  }
  static let kinds: [Decision.Kind] = [.fix, .ready, .deploy, .workflow, .verify]
  static func title(_ kind: Decision.Kind) -> String {
    switch kind {
    case .fix: return l("PR bloqueado", "PR blocked")
    case .ready: return t("Pronto para merge")
    case .deploy: return l("Deploy falhou", "Deployment failed")
    case .workflow: return t("Falha de workflow")
    case .verify: return l("Pede verificação", "Needs verification")
    default: return kind.rawValue
    }
  }
}
