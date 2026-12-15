import MateCore
import SwiftUI
import UserNotifications

extension Phase {
  var color: Color {
    switch self {
    case .failed: return .red
    case .running: return .blue
    case .waiting, .cancelled: return .orange
    case .ok: return .green
    default: return .secondary
    }
  }
  var badge: some View {
    Text(t(rawValue)).font(.caption.bold()).foregroundStyle(color).padding(.horizontal, 8).padding(
      .vertical, 4
    ).background(color.opacity(0.12), in: Capsule())
  }
}
struct Preferences: View {
  @ObservedObject var model: Monitor
  @State var draft: Options
  @State var login: Bool
  @State var erase = false
  var names: [String]? { repositories(draft.repos) }
  var body: some View {
    Form {
      Section(t("Repositórios no GitHub.com")) {
        ForEach(draft.repos.indices, id: \.self) { i in
          HStack {
            TextField(
              t("Link ou OWNER/REPO"),
              text: Binding(
                get: { draft.repos.indices.contains(i) ? draft.repos[i] : "" },
                set: { if draft.repos.indices.contains(i) { draft.repos[i] = $0 } })
            ).labelsHidden()
            Button {
              if draft.repos.count == 1 { draft.repos = [""] } else { draft.repos.remove(at: i) }
            } label: {
              Image(systemName: "minus.circle")
            }.buttonStyle(.borderless).help(t("Remover repositório"))
          }
        }
        Button {
          draft.repos.append("")
        } label: {
          Label(t("Adicionar repositório"), systemImage: "plus.circle")
        }
        Text(
          names == nil
            ? t("Cole um link https://github.com/OWNER/REPO ou digite OWNER/REPO em cada campo.")
            : t("Campos vazios e repositórios repetidos serão ignorados.")
        ).font(.caption).foregroundStyle(.secondary)
      }
      Section(t("Monitoramento")) {
        Picker(t("Atualizar a cada"), selection: $draft.interval) {
          ForEach([15, 30, 60], id: \.self) { Text("\($0) s").tag($0) }
        }.pickerStyle(.segmented)
        Toggle(t("Habilitar filtro “Minha revisão solicitada”"), isOn: $draft.include)
        Toggle(t("Manter acima das outras janelas"), isOn: $draft.pin)
        Toggle(t("Iniciar ao entrar no macOS"), isOn: $login)
      }
      RuleEditor(m: model)
      AutomationEditor(m: model)
      Appearance(m: model)
      Section(t("Notificações")) {
        ForEach(AlertKind.allCases, id: \.self) { kind in
          Toggle(
            t(kind.rawValue),
            isOn: Binding(
              get: { draft.alerts.contains(kind) },
              set: { if $0 { draft.alerts.insert(kind) } else { draft.alerts.remove(kind) } }))
        }
      }
      Button(t("Apagar configuração e histórico…"), role: .destructive) { erase = true }
        .alert(t("Apagar dados locais e desativar o início automático?"), isPresented: $erase) {
          Button(t("Apagar"), role: .destructive) {
            draft = Options()
            login = false
            model.save(draft, loginAtStart: false, erase: true)
          }
          Button(t("Cancelar"), role: .cancel) {}
        }
    }.formStyle(.grouped)
    HStack {
      Button("Demo") { model.toggleDemo() }
      if !model.rows.isEmpty { Button(t("Voltar")) { model.settings = false } }
      Spacer()
      Button(t("Salvar e acompanhar")) {
        guard let names else { return }
        draft.repos = names
        model.save(draft, loginAtStart: login)
      }.buttonStyle(.borderedProminent).disabled(names == nil)
    }.padding(12)
  }
}

struct Dashboard: View {
  @ObservedObject var m: Monitor
  func stamp(_ date: Date?) -> String {
    date?.formatted(.dateTime.day().month().hour().minute().second()) ?? "sem leitura"
  }
  func runCard(_ run: Run, _ repo: Repo) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(repo.id).font(.caption).foregroundStyle(.secondary)
      HStack {
        headline(
          run.workflowName ?? "Run #" + String(run.id),
          URL(string: "https://github.com/\(repo.id)/actions/runs/\(run.id)")!
        ).fontWeight(.semibold)
        Spacer()
        StarButton(m: m, key: repo.id + "/actions/runs/" + String(run.id))
        run.phase.badge
      }
      if run.displayTitle != run.workflowName {
        Text(run.displayTitle ?? run.headBranch ?? "—").lineLimit(2)
      }
      Text(
        ([
          run.actor.map { "@" + $0 },
          run.headBranch,
          run.event,
        ].compactMap { $0 }
          + repo.prs.filter { run.matches($0) }.map { "PR #\($0.id)" }).joined(separator: " · ")
      ).foregroundStyle(.secondary)
      HStack {
        Text(relative(run.createdAt)).help(stamp(run.createdAt))
        Text("·")
        if run.phase.active {
          Text(run.createdAt, style: .timer)
        } else {
          Text(
            Duration.seconds(max(0, run.updatedAt.timeIntervalSince(run.createdAt))).formatted(
              .time(pattern: .hourMinuteSecond)))
        }
      }.monospacedDigit().foregroundStyle(.secondary)
      if run.jobs != nil || run.phase.active { Text(run.summary).font(.caption) }
    }.card()
  }
  struct Entry: Identifiable {
    let repo: Repo
    let run: Run?
    let pr: PR?
    var id: String { repo.id + (run.map { "/run/\($0.id)" } ?? "/pr/\(pr?.id ?? 0)") }
    var date: Date { run?.updatedAt ?? pr?.updatedAt ?? .distantPast }
    var matchText: String {
      if let run {
        return
          ([run.workflowName, run.displayTitle, run.headBranch, run.actor, String(run.id)]
          .compactMap { $0 } + repo.prs.filter { run.matches($0) }.map { "#" + String($0.id) })
          .joined(separator: " ")
      }
      guard let pr else { return "" }
      return [pr.title, pr.headRefName, pr.author?.login, "#" + String(pr.id)].compactMap { $0 }
        .joined(separator: " ")
    }
    var status: BoardStatus { run?.boardStatus ?? pr?.boardStatus ?? .unknown }
  }
  func tint(_ status: BoardStatus?) -> Color {
    switch status {
    case .blocked, .failed: return .red
    case .ready, .success: return .green
    case .review, .waiting, .restricted: return .orange
    case .running, .pending: return .blue
    case .queued: return .indigo
    case .draft: return .purple
    case nil: return m.look.color
    default: return .secondary
    }
  }
  func statusButton(_ status: BoardStatus?, count: Int, known: Bool) -> some View {
    let selected = m.status == status
    let color = tint(status)
    return Button {
      m.select(selected && !m.recentFailures ? nil : status)
    } label: {
      HStack(spacing: 5) {
        Circle().fill(color).frame(width: 7, height: 7)
        Text(t(status?.rawValue ?? "Todos")).lineLimit(1).minimumScaleFactor(0.8)
        Spacer(minLength: 0)
        Text(known ? String(count) : "—").bold().monospacedDigit()
      }.font(.system(size: 12, weight: .medium)).padding(.horizontal, 8).frame(height: 29)
        .background(color.opacity(selected ? 0.21 : 0.075), in: RoundedRectangle(cornerRadius: 7))
        .overlay(
          RoundedRectangle(cornerRadius: 7).stroke(selected ? color : Color.clear, lineWidth: 1.4)
        )
        .contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
  func rank(_ value: BoardStatus) -> Int {
    [.failed, .blocked, .restricted, .running, .queued, .waiting, .pending, .review, .ready]
      .firstIndex(of: value) ?? 20
  }
  func board(_ rows: [Repo]) -> some View {
    let dates = rows.compactMap { m.tab == .actions ? $0.lastRun : $0.lastPR }
    let known =
      dates.count == rows.count && !rows.isEmpty
      && (m.demo || m.tab == .pulls || rows.allSatisfy { $0.cachedWindow == m.period })
    let bounds = m.period.bounds()
    let raw: [Entry] = rows.flatMap { repo -> [Entry] in
      if m.tab == .actions {
        if !m.demo && repo.cachedWindow != m.period { return [] }
        return repo.runs.filter {
          m.recentFailures
            ? $0.updatedAt.timeIntervalSinceNow > -86400 : bounds.contains($0.createdAt)
        }.map { Entry(repo: repo, run: $0, pr: nil) }
      }
      return repo.prs.map { Entry(repo: repo, run: nil, pr: $0) }
    }
    let entries = raw.filter {
      m.search.isEmpty || $0.matchText.localizedCaseInsensitiveContains(m.search)
    }.sorted { m.order == 1 ? $0.date < $1.date : $0.date > $1.date }
    let groups = Dictionary(grouping: entries, by: { $0.status })
    let shown = entries.filter { entry in
      if m.recentFailures { return entry.run?.phase == .failed }
      return m.status == nil || entry.status == m.status
    }
    let sequence = m.tab.statuses.filter { st in shown.contains { $0.status == st } }.sorted {
      a, b in
      if m.order == 2 { return rank(a) < rank(b) }
      let x = shown.first { $0.status == a }?.date ?? .distantPast
      let y = shown.first { $0.status == b }?.date ?? .distantPast
      return m.order == 1 ? x < y : x > y
    }
    let sections = Dictionary(grouping: shown, by: { $0.status })
    return VStack(spacing: 8) {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 6) {
          statusButton(nil, count: entries.count, known: known)
          ForEach(m.tab.statuses.filter { groups[$0] != nil || $0 == m.status }, id: \.self) {
            status in
            statusButton(status, count: groups[status]?.count ?? 0, known: known)
          }
        }
      }
      HStack {
        if m.recentFailures {
          Button(t("Últimas 24 h  ×")) { m.select(.failed) }.buttonStyle(.link)
        }
        Spacer()
        if known, let date = dates.min() {
          Text(t("Atualizado às ") + date.formatted(date: .omitted, time: .standard))
        } else {
          Text(m.busy ? t("Carregando…") : t("Leitura incompleta"))
        }
      }.font(.caption).foregroundStyle(.secondary)
      Divider()
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 8, pinnedViews: [.sectionHeaders]) {
          if m.stats && m.tab == .actions { RunReport(runs: shown.compactMap { $0.run }) }
          ForEach(rows.filter { !$0.issues.isEmpty }) { repo in
            Text(repo.id + " · " + repo.issues.joined(separator: " · ")).font(.caption)
              .foregroundStyle(.orange)
          }
          if shown.isEmpty {
            VStack(spacing: 10) {
              Image(systemName: known ? "tray" : "arrow.triangle.2.circlepath").font(.title2)
                .foregroundStyle(.secondary)
              Text(
                known
                  ? t("Nenhum resultado para estes filtros")
                  : m.busy ? t("Consultando o GitHub…") : t("Dados indisponíveis")
              ).font(.headline)
              if m.status != nil { Button(t("Ver todos os status")) { m.select(nil) } }
            }.frame(maxWidth: .infinity).padding(.vertical, 24)
          }
          ForEach(sequence, id: \.self) { status in
            if let items = sections[status] {
              Section {
                ForEach(items) { entry in
                  if let run = entry.run { runCard(run, entry.repo) }
                  if let pr = entry.pr { pullCard(pr, entry.repo) }
                }
              } header: {
                HStack {
                  Circle().fill(tint(status)).frame(width: 8, height: 8)
                  Text(t(status.rawValue)).bold()
                  Text(String(items.count)).foregroundStyle(.secondary)
                  Spacer()
                }.padding(.vertical, 7).background(Color(nsColor: .windowBackgroundColor))
              }
            }
          }
        }
      }.id([m.tab.rawValue, m.status?.rawValue ?? "", m.user, m.filter, String(m.recentFailures)])
    }.padding(.horizontal, 12).padding(.top, 10)
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Bot(mood: .idle, skin: m.look.skin).frame(width: 29, height: 29)
        Text(m.settings ? t("Preferências") : "MergeMate").font(
          .system(size: 16, weight: .bold, design: .rounded))
        Spacer()
        if m.busy { ProgressView().controlSize(.small) }
        if !m.settings && !m.privacy {
          if m.rules.mode != .companion {
            Text(m.rules.mode.rawValue).font(.caption).foregroundStyle(.secondary)
          }
          Button("⌘K") { m.palette = true }.keyboardShortcut("k", modifiers: .command)
          Button {
            m.toggleDemo()
          } label: {
            Text(m.demo ? l("Sair da demo", "Exit demo") : "Demo").font(.caption.bold())
          }
          Button {
            m.privacy = true
          } label: {
            Image(systemName: "lock.shield")
          }.help(l("Modo apresentação", "Presentation mode"))
          Button {
            m.look.robot.toggle()
          } label: {
            Image(systemName: m.look.robot ? "face.smiling.fill" : "face.smiling")
          }.help(l("Alternar robô", "Toggle robot"))
          Button {
            m.showSummary?()
          } label: {
            Image(systemName: "rectangle.on.rectangle")
          }.help(t("Mostrar resumo flutuante"))
          Button {
            if m.demo {
              m.rows = Demo.rows()
              if m.tab == .now {
                m.rows[0].prs.removeAll { $0.id == 1042 }
                m.rows[0].runs.removeAll { $0.headSha == "demo-0" }
              }
              m.react(.success)
              m.say(l("Build concluída!", "Build passed!"))
            } else {
              m.refresh()
            }
          } label: {
            Image(systemName: "arrow.clockwise")
          }.disabled(m.busy).help(t("Atualizar agora"))
          if !m.demo {
            Button {
              m.settings = true
            } label: {
              Image(systemName: "gearshape")
            }.help(t("Preferências"))
          }
        }
        Button {
          NSApp.keyWindow?.orderOut(nil)
        } label: {
          Image(systemName: "eye.slash")
        }.help(t("Ocultar"))
        Button {
          NSApp.terminate(nil)
        } label: {
          Image(systemName: "power")
        }.help(t("Encerrar"))
      }.buttonStyle(.borderless).padding(.horizontal, 14).padding(.vertical, 9)
      if !m.privacy && (!m.warning.isEmpty || !m.notice.isEmpty) {
        Text(m.warning + " " + m.notice).foregroundStyle(.orange).padding(8)
      }
      Divider()
      if m.privacy {
        Spacer()
        Image(systemName: "lock.shield.fill").font(.largeTitle)
        Text(l("Modo apresentação", "Presentation mode")).font(.headline)
        Button(l("Mostrar dados", "Reveal data")) { m.privacy = false }
        Spacer()
      } else if m.settings {
        Preferences(model: m, draft: m.options, login: m.login)
      } else {
        tabs
        HStack {
          Picker("Repositório", selection: $m.filter) {
            Text(t("Todos os projetos")).tag("")
            ForEach(m.rows) { Text($0.id).tag($0.id) }
          }.labelsHidden()
          if m.tab != .agents {
            Picker("Usuário", selection: $m.user) {
              Text(m.me.isEmpty ? t("Eu") : t("Eu · @") + m.me).tag("@me")
              if (m.tab == .pulls || m.tab == .now) && (m.options.include || m.demo) {
                Text(t("Minha revisão solicitada")).tag("@reviews")
              }
              Text(l("Meus agentes", "My agents")).tag("@agents")
              Text(l("Favoritos", "Favorites")).tag("@favorites")
              Text(l("Equipe", "Team")).tag("*")
              ForEach(m.users, id: \.self) { Text("@" + $0).tag($0) }
            }.labelsHidden().help(t("Filtrar pelo autor do PR ou pelo autor original da execução"))
          }
          Text("\(m.options.interval) s").foregroundStyle(.secondary)
        }.padding(.horizontal).padding(.top, 10)
        if m.tab != .insights { controls }
        content
      }
    }.sheet(isPresented: $m.palette) { CommandPalette(m: m) }
      .sheet(item: $m.contextItem) { item in PacketView(m: m, item: item) }
      .tint(m.look.color).environment(
        \.locale, Locale(identifier: Language.english ? "en_US" : "pt_BR")
      ).frame(minWidth: 488, minHeight: 536).background(Color(nsColor: .windowBackgroundColor))
  }
}
extension View {
  func card() -> some View {
    frame(maxWidth: .infinity, alignment: .leading).padding(13)
      .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).stroke(.primary.opacity(0.09)))
  }
}

extension Metric {
  var tint: Color {
    switch self {
    case .blocked: return .red
    case .review: return .orange
    case .ready: return .green
    case .queue: return .blue
    case .failure: return .pink
    }
  }
  var symbol: String {
    switch self {
    case .blocked: return "xmark.octagon.fill"
    case .review: return "person.crop.circle.badge.clock"
    case .ready: return "checkmark.circle.fill"
    case .queue: return "hourglass"
    case .failure: return "exclamationmark.triangle.fill"
    }
  }
}

struct FloatingSummary: View {
  @ObservedObject var m: Monitor
  let open: (Metric?) -> Void
  let hide: () -> Void
  func counter(_ metric: Metric) -> some View {
    let rows = m.selected
    let known =
      !rows.isEmpty && rows.allSatisfy { metric.isPR ? $0.lastPR != nil : $0.lastRun != nil }
    let n = rows.reduce(0) { sum, row in
      sum
        + (metric.isPR
          ? row.prs.filter { $0.metric == metric }.count
          : row.runs.filter { metric.includes($0) }.count)
    }
    return Button {
      open(metric)
    } label: {
      HStack(spacing: 10) {
        Image(systemName: metric.symbol).frame(width: 20).foregroundStyle(metric.tint)
        Text(t(metric.rawValue)).font(.system(size: 13, weight: .medium))
        Spacer()
        Text(known ? String(n) : "—").font(.system(size: 20, weight: .bold, design: .rounded))
          .monospacedDigit().foregroundStyle(metric.tint)
      }.padding(.horizontal, 10).frame(height: 34).background(
        metric.tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 8)
      ).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack {
        Image(systemName: "point.3.connected.trianglepath.dotted").overlay(DragHandle()).help(
          t("Arraste para mover"))
        Text(
          m.user == "@agents"
            ? t("Agentes")
            : m.user == "@favorites"
              ? l("Favoritos", "Favorites")
              : m.user == "@reviews"
                ? t("Revisões")
                : m.user == "@me" ? t("Eu") : m.user == "*" ? t("Todos") : "@" + m.user
        ).font(.headline)
        Spacer()
        if m.busy { ProgressView().controlSize(.mini) }
        Button {
          open(nil)
        } label: {
          Image(systemName: "arrow.up.left.and.arrow.down.right")
        }.help(t("Abrir painel"))
        Button(action: hide) { Image(systemName: "eye.slash") }.help(t("Ocultar resumo"))
      }.buttonStyle(.borderless)
      Text(m.demo ? "DEMO" : m.filter.isEmpty ? t("Todos os projetos") : m.filter).foregroundStyle(
        .secondary
      ).font(
        .caption)
      Text("PULL REQUESTS").font(.caption2.bold()).tracking(1).padding(.top, 4)
      counter(.blocked)
      counter(.review)
      counter(.ready)
      Text("ACTIONS").font(.caption2.bold()).tracking(1).padding(.top, 4)
      if m.user == "@reviews" {
        Text(t("Filtro exclusivo de PRs")).font(.caption).foregroundStyle(.secondary)
      } else {
        counter(.queue)
        counter(.failure)
      }
      if !m.warning.isEmpty || m.selected.contains(where: { !$0.issues.isEmpty }) {
        Text(t("Dados parciais · confira o painel")).foregroundStyle(.orange).font(.caption)
      } else if let date = m.selected.flatMap({ [$0.lastPR, $0.lastRun] }).compactMap({ $0 }).min()
      {
        Text(t("Atualizado às ") + date.formatted(date: .omitted, time: .standard)).font(.caption)
          .foregroundStyle(.secondary)
      } else {
        Text(t("Aguardando leitura…")).font(.caption)
      }
    }.lineLimit(1).padding(12).frame(width: 267).background(.regularMaterial)
  }
}

struct DragHandle: NSViewRepresentable {
  final class Handle: NSView {
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
  }
  func makeNSView(context: Context) -> Handle { Handle() }
  func updateNSView(_ nsView: Handle, context: Context) {}
}
