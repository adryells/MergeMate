import MateCore
import ServiceManagement
import SwiftUI
import UserNotifications

enum AlertKind: String, CaseIterable, Codable {
  case failure = "Falha de workflow"
  case success = "Sucesso de workflow"
  case ci = "Falha de CI"
  case approved = "Aprovação"
  case changes = "Mudanças solicitadas"
  case ready = "Rascunho pronto para revisão"
}
struct Options: Codable, Equatable {
  var repos = [""], interval = 30, pin = false, include = false, alerts = Set<AlertKind>()
}
struct History: Codable {
  var states = [String: String]()
  var initialized = Set<String>()
  mutating func changes(_ repo: Repo) -> [(AlertKind, String)] {
    var result = [(AlertKind, String)]()
    let prefix = repo.id + "/"
    var fresh = [String: String]()
    for run in repo.runs {
      let key = prefix + "run/\(run.id)/\(run.attempt ?? 0)"
      if run.phase == .unknown || (run.phase == .failed && repo.prs.contains(where: run.matches)) {
        fresh[key] = states[key]
        continue
      }
      fresh[key] = run.phase.rawValue
      if initialized.contains(prefix + "run"),
        states[key] != nil || run.updatedAt.timeIntervalSinceNow > -120, states[key] != fresh[key],
        run.phase == .failed || run.phase == .ok
      {
        result.append(
          (
            run.phase == .failed ? .failure : .success,
            "\(repo.id) · \(run.workflowName ?? "Actions") #\(run.id)"
          ))
      }
    }
    for pr in repo.prs {
      let key = prefix + "pr/\(pr.id)/"
      let body = "\(repo.id) · PR #\(pr.id)"
      if let draft = pr.isDraft {
        fresh[key + "draft"] = String(draft)
        if !draft && states[key + "draft"] == "true" { result.append((.ready, body)) }
      }
      if pr.ci != .unknown {
        fresh[key + "ci"] = pr.ci.rawValue
        if let old = states[key + "ci"], pr.ci == .failed, !pr.requiredFailures.isEmpty,
          old != pr.ci.rawValue
        {
          result.append((.ci, body))
        }
      } else {
        fresh[key + "ci"] = states[key + "ci"]
      }
      fresh[key + "review"] = pr.reviewDecision ?? ""
      if let old = states[key + "review"], old != fresh[key + "review"] {
        if pr.reviewDecision == "APPROVED" { result.append((.approved, body)) }
        if pr.reviewDecision == "CHANGES_REQUESTED" { result.append((.changes, body)) }
      }
    }
    if repo.lastRun != nil { initialized.insert(prefix + "run") }
    states = states.filter { !$0.key.hasPrefix(prefix) }
    states.merge(fresh) { _, v in v }
    return result
  }
}

@MainActor final class Monitor: ObservableObject {
  @Published var look = Experience.load() {
    didSet {
      Language.english = look.language == "en"
      if !demo { persist(look, "experience") }
      render?()
    }
  }
  @Published var rules = RuleBook.load() {
    didSet {
      if !demo { persist(rules, "rules") }
      if !rules.bridge { externalTasks = [] }
      if oldValue.mode != rules.mode || oldValue.quietUntil != rules.quietUntil {
        if quiet { bubble = "" }
        render?()
      }
      if oldValue.mode == .away && rules.mode != .away { report() }
      if oldValue.deploy != rules.deploy && !demo && !settings && originalRules == nil {
        generation += 1
        cycle?.cancel()
        refresh()
      }
    }
  }
  @Published var externalTasks = [AgentTask]()
  @Published var digest = ""
  @Published var palette = false
  @Published var contextItem: Decision?
  @Published var sleeping = false
  var seenDecisions = [String: Set<String>]()
  var eventsSince = 0
  var lastDigest = Date()
  var originalRules: RuleBook?
  @Published var demo = false
  @Published var privacy = false {
    didSet {
      if privacy {
        bubble = ""
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
      }
      render?()
    }
  }
  @Published var search = ""
  @Published var stats = false
  @Published var order = (UserDefaults.standard.object(forKey: "order") as? Int ?? 2) {
    didSet { if !demo { UserDefaults.standard.set(order, forKey: "order") } }
  }
  @Published var period =
    UserDefaults.standard.data(forKey: "period").flatMap {
      try? JSONDecoder().decode(WindowRange.self, from: $0)
    } ?? WindowRange()
  var robotSize: CGSize {
    let edge = ceil(112 * look.size)
    return bubble.isEmpty || !look.messages
      ? CGSize(width: edge, height: edge) : CGSize(width: 220, height: edge + 60)
  }
  @Published var bubble = "" { didSet { render?() } }
  var bubbleTask: Task<Void, Never>?
  var speak: ((String) -> Void)?
  @Published var eventMood: Mood?
  var moodTask: Task<Void, Never>?
  func phrase(_ kind: AlertKind) -> String {
    guard look.friendly else { return t(kind.rawValue) }
    switch kind {
    case .approved: return l("Aprovaram seu PR!", "Your PR was approved!")
    case .success: return l("Passou! Bom trabalho.", "It passed! Nice work.")
    case .failure, .ci: return l("Ops! Um teste falhou.", "Heads up! A check failed.")
    case .changes: return l("Tem feedback para você.", "New feedback for you.")
    case .ready: return l("Hora da revisão!", "Time for review!")
    }
  }
  func react(_ kind: AlertKind) {
    switch kind {
    case .failure, .ci, .changes: eventMood = .worried
    case .approved: eventMood = .approved
    default: eventMood = .celebrate
    }
    if look.sound && !options.alerts.contains(kind) { NSSound(named: "Pop")?.play() }
    moodTask?.cancel()
    moodTask = Task {
      try? await Task.sleep(for: .seconds(9))
      if !Task.isCancelled { eventMood = nil }
    }
  }
  func say(_ text: String) {
    guard !quiet else { return }
    if look.voice && look.robot && !demo { speak?(text) }
    if look.messages {
      bubble = (look.friendly ? "✦ " : "") + text
      bubbleTask?.cancel()
      bubbleTask = Task {
        try? await Task.sleep(for: .seconds(6))
        if !Task.isCancelled { bubble = "" }
      }
    }
  }
  func persist<T: Encodable>(_ value: T, _ key: String) {
    UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
  }
  func changeWindow(_ range: WindowRange) {
    if !demo { cycle?.cancel() }
    period = range
    if !demo { persist(period, "period") }
    select(nil)
    generation += 1
    refresh()
  }
  private var snapshot: (WindowRange, Int, BoardTab, BoardStatus?, String, Experience)?
  func toggleDemo() {
    if !demo { snapshot = (period, order, tab, status, filter, look) }
    generation += 1
    cycle?.cancel()
    demo.toggle()
    digest = ""
    if demo {
      originalRules = rules
      rules = RuleBook()
    } else if let previous = originalRules {
      rules = previous
      originalRules = nil
    }
    next = .distantPast
    settings = false
    user = "@me"
    filter = ""
    search = ""
    warning = ""
    notice = ""
    bubble = ""
    select(nil)
    if demo {
      me = "nova"
      period = WindowRange()
      order = 2
      rows = Demo.rows()
      tab = .now
    } else {
      me = ""
      rows = options.repos.filter(valid).map { Repo(id: $0) }
      settings = rows.isEmpty
      if let (oldPeriod, oldOrder, oldTab, oldStatus, oldFilter, oldLook) = snapshot {
        period = oldPeriod
        order = oldOrder
        tab = oldTab
        status = oldStatus
        filter = oldFilter
        look = oldLook
      }
      snapshot = nil
    }
    render?()
    refresh()
    if demo { say(l("Testes falharam no PR #1042", "Tests failed on PR #1042")) }
  }
  @Published var options: Options
  @Published var rows = [Repo]()
  @Published var busy = false
  @Published var settings = false
  @Published var warning = ""
  @Published var notice = ""
  @Published var filter = "" {
    didSet { if !demo { UserDefaults.standard.set(filter, forKey: "project") } }
  }
  @Published var me = ""
  @Published var user = "@me" { didSet { render?() } }
  var users: [String] {
    var ids = Set(rows.flatMap { $0.prs.compactMap { $0.author?.login } })
    for run in rows.flatMap(\.runs) {
      if let actor = run.actor { ids.insert(actor) }
    }
    if user != "*" && !user.hasPrefix("@") { ids.insert(user) }
    return ids.filter { $0.lowercased() != me.lowercased() }.sorted()
  }
  var visible: [Repo] { scopes }
  var selected: [Repo] { visible.filter { filter.isEmpty || $0.id == filter } }
  @Published var tab: BoardTab = .actions {
    didSet { if !demo { UserDefaults.standard.set(tab.rawValue, forKey: "tab") } }
  }
  @Published var status: BoardStatus? {
    didSet { if !demo { UserDefaults.standard.set(status?.rawValue, forKey: "status") } }
  }
  @Published var recentFailures = false
  func select(_ value: BoardStatus?, recent: Bool = false) {
    status = value
    recentFailures = recent
  }
  func navigate(_ target: BoardTab, metric: Metric? = nil) {
    if metric == .queue && period.days == 0 { changeWindow(WindowRange()) }
    if target != .pulls && target != .now && user == "@reviews" { user = "@me" }
    search = ""
    tab = target
    select(metric?.status, recent: metric == .failure)
  }
  var showSummary: (() -> Void)?

  var history: History
  var generation = 0
  var next = Date.distantPast
  var timer: Timer?
  var render: (() -> Void)?
  var login: Bool {
    SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval
  }
  var active: Int { visible.flatMap(\.runs).filter { $0.phase.active }.count }
  var failed: Bool {
    visible.flatMap(\.runs).contains {
      $0.phase == .failed && $0.updatedAt.timeIntervalSinceNow > -86400
    }
  }
  init() {
    let defaults = UserDefaults.standard
    options =
      defaults.data(forKey: "options").flatMap { try? JSONDecoder().decode(Options.self, from: $0) }
      ?? Options()
    history =
      defaults.data(forKey: "history").flatMap { try? JSONDecoder().decode(History.self, from: $0) }
      ?? History()
    settings = repositories(options.repos) == nil
    rows = options.repos.filter(valid).map { Repo(id: $0) }
    if let id = defaults.string(forKey: "project"), options.repos.contains(id) { filter = id }
    Language.english = look.language == "en"
    tab = .now
    if let last = BoardStatus(rawValue: defaults.string(forKey: "status") ?? ""),
      tab.statuses.contains(last)
    {
      status = last
    }
  }
  func start() {
    refresh()
    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      Task { @MainActor in
        guard let self else { return }
        if Date() >= self.next { self.refresh() }
        if self.rules.mode == .productivity && !self.quiet
          && Date().timeIntervalSince(self.lastDigest) > 1800
        {
          self.report()
        }
      }
    }
  }
  func save(_ value: Options, loginAtStart: Bool, erase: Bool = false) {
    cycle?.cancel()
    generation += 1
    if !erase {
      rules.automations.removeAll { !$0.repository.isEmpty && !value.repos.contains($0.repository) }
      rules.following = rules.following.filter { pair in
        value.repos.contains { pair.key.hasPrefix($0 + "/") }
      }
      rules.favorites = rules.favorites.filter { key in
        value.repos.contains { key.hasPrefix($0 + "/") }
      }
      rules.paused = rules.paused.filter { pair in
        pair.value > Date()
          && (!pair.key.contains("/") || value.repos.contains { pair.key.hasPrefix($0 + "/") })
      }
    }
    if !value.include && user == "@reviews" { user = "@me" }
    options = value
    select(nil)
    if !value.repos.contains(filter) { filter = "" }

    notice = ""
    warning = ""
    rows = value.repos.filter(valid).map { Repo(id: $0) }
    let defaults = UserDefaults.standard
    if erase {
      history = History()
      look = Experience()
      period = WindowRange()
      order = 0
      user = "@me"
      search = ""
      tab = .now
      rules = RuleBook()
      seenDecisions = [:]
      for key in [
        "options", "history", "experience", "period", "order", "status", "tab", "project",
        "summaryHidden", "rules",
      ] { defaults.removeObject(forKey: key) }
      UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    } else {
      defaults.set(try? JSONEncoder().encode(options), forKey: "options")
      history.states = history.states.filter { pair in
        value.repos.contains { pair.key.hasPrefix($0 + "/") }
      }
      history.initialized = history.initialized.filter { key in
        value.repos.contains { key.hasPrefix($0 + "/") }
      }
      defaults.set(try? JSONEncoder().encode(history), forKey: "history")
    }
    settings = erase
    render?()
    next = .distantPast
    refresh()
    let version = generation
    Task {
      do {
        if loginAtStart != login {
          if loginAtStart {
            try SMAppService.mainApp.register()
          } else {
            try await SMAppService.mainApp.unregister()
          }
        }
        if SMAppService.mainApp.status == .requiresApproval {
          notice = t("Autorize em Ajustes do Sistema → Geral → Itens de Início.")
        }
      } catch {
        notice = t("Confira Itens de Início nos Ajustes do Sistema e a localização do app.")
      }
      if !value.alerts.isEmpty || rules.decisionAlerts
        || rules.automations.contains(where: { $0.effect == .notify })
      {
        let granted = try? await UNUserNotificationCenter.current().requestAuthorization(options: [
          .alert, .sound,
        ])
        if granted != true && version == generation {
          notice += t(" Ative os alertas em Ajustes do Sistema → Notificações.")
        }
      }
    }
  }
  var cycle: Task<Void, Never>?
  func refresh() {
    guard !busy else { return }
    if demo || rows.isEmpty {
      next = Date().addingTimeInterval(60)
      return
    }
    busy = true
    let version = generation
    if rules.bridge {
      let loaded = Bridge.tasks(repos: options.repos)
      for task in loaded where ["needs_input", "done", "failed"].contains(task.state) {
        if let prior = externalTasks.first(where: {
          $0.id == task.id && $0.agent == task.agent && $0.repo == task.repo
        }), prior.state != task.state {
          eventsSince += 1
          if !quiet && rules.mode != .productivity {
            say(task.agent + " · " + task.id + " · " + task.state)
          }
        }
      }
      externalTasks = loaded
    }
    let deploy = rules.deploy
    cycle = Task {
      defer {
        busy = false
        if version == generation {
          let limited = ([warning] + rows.flatMap(\.issues)).contains {
            $0.contains(t(Problem.limit.rawValue))
          }
          next = Date().addingTimeInterval(limited ? 300 : Double(options.interval))
          render?()
        } else {
          refresh()
        }
      }
      do {
        let account = try await GH.account()
        guard version == generation else { return }
        if !me.isEmpty && me != account {
          rows = options.repos.filter(valid).map { Repo(id: $0) }
          history = History()
          user = "@me"
        }
        me = account
        warning = ""
        let include = options.include
        let window = period
        await withTaskGroup(of: Repo.self) { group in
          var queue = rows.makeIterator()
          for _ in 0..<4 {
            if let repo = queue.next() {
              group.addTask {
                await repo.refresh(include, me: account, window: window, deploy: deploy)
              }
            }
          }
          for await repo in group {
            guard version == generation, let i = rows.firstIndex(where: { $0.id == repo.id }) else {
              continue
            }
            if let pending = queue.next() {
              group.addTask {
                await pending.refresh(include, me: account, window: window, deploy: deploy)
              }
            }
            let previous = rows[i]
            rows[i] = repo
            await scan(repo)
            guard version == generation else { continue }
            var scoped = repo.scoped(to: "@me", me: account)
            let suppressed = Set(
              scoped.decisions(ignored: rules.ignored, hours: rules.hours).filter {
                self.rules.hidden($0) || self.rules.effect($0) == .notify
              }.map(\.id))
            scoped.prs.removeAll { suppressed.contains(repo.id + "/pull/" + String($0.id)) }
            scoped.runs.removeAll { run in
              self.rules.ignored.contains(run.workflowName?.lowercased() ?? "")
                || suppressed.contains(repo.id + "/actions/runs/" + String(run.id))
                || (run.event?.hasPrefix("pull_request") == true
                  && repo.prs.contains {
                    $0.headRefName == run.headBranch && $0.headRefOid != run.headSha
                  })
            }

            if !quiet && rules.mode == .companion && previous.lastRun != nil,
              let run = scoped.runs.first(where: { run in
                run.phase.active
                  && !previous.runs.contains(where: { $0.id == run.id && $0.phase == run.phase })
              })
            {
              say(t(run.phase.rawValue) + " · " + (run.workflowName ?? "Actions"))
            }
            for (kind, body) in history.changes(scoped) {
              guard
                !quiet && version == generation && rules.mode == .companion && !rules.decisionAlerts
              else { continue }
              react(kind)
              say(phrase(kind) + " · " + body)
              guard options.alerts.contains(kind) else { continue }
              let content = UNMutableNotificationContent()
              content.title = t(kind.rawValue)
              content.body = body
              content.sound = look.sound ? .default : nil
              try? await UNUserNotificationCenter.current().add(
                .init(identifier: UUID().uuidString, content: content, trigger: nil))
            }
            UserDefaults.standard.set(try? JSONEncoder().encode(history), forKey: "history")
            render?()
          }
        }
      } catch {
        if version == generation {
          warning = message(error)
          for i in rows.indices {
            rows[i].stalePR = true
            rows[i].staleRuns = true
            rows[i].deliveryDate = nil
            for j in rows[i].prs.indices { rows[i].prs[j].validationFailed = true }
          }
        }
      }
    }
  }
}
