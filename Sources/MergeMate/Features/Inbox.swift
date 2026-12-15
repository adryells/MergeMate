import MateCore
import SwiftUI

struct PacketView: View {
  @ObservedObject var m: Monitor
  let item: Decision
  @Environment(\.dismiss) var dismiss
  @State private var status = ""
  @State private var working = false
  @State private var insight = ""
  @State private var model = ""
  @State private var models = [String]()
  @State private var editor = ""
  let editors = [
    "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "com.apple.dt.Xcode",
    "com.apple.TextEdit",
  ]
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Label(l("Contexto para investigação", "Investigation context"), systemImage: "doc.on.doc")
          .font(.title2.bold())
        Spacer()
        Button(l("Fechar", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
      }
      Text(
        l(
          "Revise antes de compartilhar. Sem logs, código ou envio automático.",
          "Review before sharing. No logs, code or automatic uploads.")
      ).foregroundStyle(.secondary)
      ScrollView {
        VStack(alignment: .leading) {
          if !insight.isEmpty {
            Text(l("Hipótese · IA local", "Suggestion · local AI")).bold()
            Text(insight).padding(.bottom, 10)
          }
          Text(item.context).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }.card()
      HStack {
        Picker("IA", selection: $model) {
          Text("Apple Intelligence").tag("")
          ForEach(models, id: \.self) { name in Text(name).tag(name) }
        }
        Button("Ollama") {
          Task {
            do {
              models = try await LocalModels().installed()
              status =
                models.isEmpty
                ? l("Nenhum modelo local", "No installed model")
                : l("Escolha o modelo", "Choose model")
            } catch { status = l("Ollama indisponível", "Ollama unavailable") }
          }
        }
        Picker("Editor", selection: $editor) {
          Text(l("Padrão", "Default")).tag("")
          ForEach(editors, id: \.self) { id in
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
              Text(url.deletingPathExtension().lastPathComponent).tag(id)
            }
          }
        }
      }
      if !model.isEmpty {
        Text(
          l(
            "Enviar esta prévia ao Ollama local ao clicar em Explicar.",
            "Explain sends this preview to local Ollama.")
        ).font(.caption)
      }
      Text(status).foregroundStyle(.secondary)
      HStack {
        Button(l("Explicar com IA local", "Explain locally")) {
          working = true
          Task {
            if model.isEmpty {
              insight = await LocalExplanation.explain(item)
            } else {
              do { insight = try await LocalModels().explain(item, model: model) } catch {
                status = l("Modelo indisponível", "Model unavailable")
              }
            }
            working = false
          }
        }
        Button(l("Copiar", "Copy")) { send(false) }.buttonStyle(.borderedProminent)
        Button(l("Abrir no editor…", "Open in editor…")) { send(true) }
      }.disabled(working)
    }.padding(20).frame(width: 510, height: 420)
  }
  func send(_ editor: Bool) {
    working = true
    Task {
      defer { working = false }
      do {
        if !m.demo, let n = item.number {
          let current = try await Repo(id: item.repo).currentHead(n)
          guard current == item.sha else {
            status = l(
              "Novo commit. Atualize o painel e reabra o contexto.",
              "New commit. Refresh and reopen context.")
            return
          }
        }
        guard !Task.isCancelled && !m.privacy else { return }
        if editor {
          let save = NSSavePanel()
          save.nameFieldStringValue = "MergeMate.md"
          guard save.runModal() == .OK, let url = save.url else { return }
          try item.context.write(to: url, atomically: true, encoding: .utf8)
          if !self.editor.isEmpty,
            let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: self.editor)
          {
            _ = try await NSWorkspace.shared.open(
              [url], withApplicationAt: app, configuration: .init())
          } else {
            NSWorkspace.shared.open(url)
          }
        } else {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(item.context, forType: .string)
          status = l("Copiado para a área de transferência.", "Copied to clipboard.")
        }
      } catch {
        status = l("Não foi possível confirmar ou exportar.", "Could not verify or export.")
      }
    }
  }
}
struct DecisionCard: View {
  @ObservedObject var m: Monitor
  let item: Decision
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        if m.rules.effect(item) == .highlight {
          Image(systemName: "pin.fill").foregroundStyle(.orange)
        }
        Label(
          item.reason, systemImage: item.kind == .ready ? "checkmark.circle.fill" : "circle.fill"
        ).foregroundStyle(item.tint).font(.callout.bold())
        Spacer()
        Text(item.date, style: .relative).font(.caption).foregroundStyle(.secondary)
      }
      Text(item.title).font(.system(size: 16, weight: .semibold)).lineLimit(2)
      Text(
        item.repo + (item.number.map { "  #" + String($0) } ?? "") + "   ·   "
          + String(item.sha.prefix(8))
      ).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
      ForEach(Array(item.evidence.prefix(4).enumerated()), id: \.offset) { _, e in
        Text(e).font(.callout).lineLimit(2)
      }
      DisclosureGroup(l("Por que apareceu?", "Why is this here?")) {
        VStack(alignment: .leading, spacing: 5) {
          Text(m.explanation(item)).foregroundStyle(.secondary)
          ForEach(Array(item.evidence.dropFirst(4).enumerated()), id: \.offset) { _, e in Text(e) }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }.font(.caption)
      HStack {
        if !m.demo, let url = item.url { Link(l("Abrir ↗", "Open ↗"), destination: url) }
        if !m.demo, let n = item.number,
          let pr = m.rows.first(where: { $0.id == item.repo })?.prs.first(where: { $0.id == n }),
          let result = pr.policy?.checks.first(where: { $0.required && $0.phase == .failed }),
          let raw = result.url, let url = URL(string: raw), url.scheme == "https",
          url.host == "github.com", url.user == nil, url.password == nil
        {
          Link(l("Ver falha ↗", "Failed check ↗"), destination: url)
        }
        Button(l("Preparar contexto", "Prepare context")) { m.contextItem = item }
        Spacer()
        if item.kind != .agent && item.kind != .deploy { StarButton(m: m, key: item.id) }
        Menu {
          Button(l("Adiar 1 hora", "Snooze 1 hour")) { m.pause(item, permanent: false) }
          Button(l("Silenciar item", "Mute item")) { m.pause(item, permanent: true) }
        } label: {
          Image(systemName: "ellipsis.circle")
        }.fixedSize()
      }.controlSize(.small)
    }.card()
  }
}
struct StarButton: View {
  @ObservedObject var m: Monitor
  let key: String
  var body: some View {
    Button {
      m.toggleStar(key)
    } label: {
      Image(systemName: m.rules.favorites.contains(key) ? "star.fill" : "star")
    }.buttonStyle(.plain).foregroundStyle(.orange).help(l("Favoritos", "Favorites"))
  }
}
struct Inbox: View {
  @ObservedObject var m: Monitor
  func matches(_ item: Decision) -> Bool {
    m.search.isEmpty
      || ([item.title, item.id, item.reason, item.sha] + item.evidence).joined(separator: " ")
        .localizedCaseInsensitiveContains(m.search)
  }
  var body: some View {
    let filtered = (m.tab == .agents ? m.agentCards : m.decisions).filter(matches)
    let items =
      m.order == 2
      ? filtered : filtered.sorted { m.order == 1 ? $0.date < $1.date : $0.date > $1.date }
    let rows = m.tab == .agents ? m.rows : m.selected
    let loading = rows.contains { $0.lastPR == nil || $0.lastRun == nil }
    let partial = rows.contains {
      !$0.issues.isEmpty || $0.prs.contains { $0.policy?.complete != true }
    }
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 10) {
        HStack {
          Text(
            m.tab == .agents
              ? l("Tarefas acompanhadas", "Tracked tasks") : l("Precisa de você", "Needs you")
          ).font(.title2.bold())
          Text(String(items.count)).font(.headline).foregroundStyle(m.look.color)
          Spacer()
          if !m.rules.paused.isEmpty {
            Button(l("Restaurar adiados", "Resume muted")) { m.rules.paused.removeAll() }
          }
        }
        if !m.digest.isEmpty {
          HStack {
            Text(m.digest)
            Spacer()
            Button("×") { m.digest = "" }
          }.card()
        }
        if partial {
          Label(
            l(
              "Alguns requisitos ou dados não foram confirmados.",
              "Some requirements or data could not be verified."),
            systemImage: "exclamationmark.triangle"
          ).font(.caption).foregroundStyle(.orange)
        }
        ForEach(rows.filter { !$0.issues.isEmpty }) { row in
          Text(row.id + " · " + row.issues.joined(separator: " · ")).foregroundStyle(.orange)
        }
        if items.isEmpty {
          VStack(spacing: 10) {
            Bot(mood: loading ? .waiting : .idle, skin: m.look.skin).frame(width: 88, height: 88)
            Text(empty(loading)).multilineTextAlignment(.center).foregroundStyle(.secondary)
          }.frame(maxWidth: .infinity).padding(18)
        }
        ForEach(items) { item in DecisionCard(m: m, item: item) }
        if m.tab == .agents {
          ForEach(m.rules.following.keys.sorted(), id: \.self) { key in
            HStack {
              Text((m.rules.following[key] ?? "") + " · " + key).lineLimit(1)
              Spacer()
              Button(l("Remover", "Remove")) { m.rules.following[key] = nil }
            }
          }
          if !m.demo {
            Toggle(
              l(
                "Ler eventos locais em ~/.mergemate/events",
                "Read local events from ~/.mergemate/events"), isOn: $m.rules.bridge)
          }
        }
      }.padding(14)
    }
  }
  func empty(_ loading: Bool) -> String {
    if loading && m.busy { return t("Consultando o GitHub…") }
    if m.tab == .agents {
      return l(
        "Use Seguir em um PR ou conecte eventos locais pela CLI.",
        "Follow a PR or connect local CLI events.")
    }
    if loading || !m.warning.isEmpty { return t("Dados indisponíveis") }
    return m.search.isEmpty
      ? l("Nenhuma intervenção confirmada neste escopo.", "No confirmed action in this scope.")
      : t("Nenhum resultado para estes filtros")
  }
}
struct DeliveryBoard: View {
  @ObservedObject var m: Monitor
  @State private var environment = ""
  var body: some View {
    let all = m.selected.flatMap(\.deliveries)
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 12) {
        if !m.demo {
          Toggle(
            l("Acompanhar GitHub Deployments", "Watch GitHub Deployments"), isOn: $m.rules.deploy)
        }
        if m.demo || m.rules.deploy {
          Picker(l("Ambiente", "Environment"), selection: $environment) {
            Text(t("Todos")).tag("")
            ForEach(Set(all.map(\.environment)).sorted(), id: \.self) { Text($0).tag($0) }
          }
          Text(
            l(
              "Eu inclui apenas entregas vinculadas ao SHA integrado dos meus PRs. Equipe mostra também as sem autoria confirmada.",
              "Me includes only deployments matched to my merged PR SHA. Team also shows unattributed deployments."
            )
          ).font(.caption).foregroundStyle(.secondary)
          ForEach(m.selected) { r in
            if r.deliveryDate == nil {
              Text(
                r.id + " · "
                  + (r.issues.first(where: { $0.hasPrefix("Deploy") }) ?? t("Aguardando leitura…"))
              ).foregroundStyle(.secondary)
            }
            let revisions = Dictionary(
              grouping: r.deliveries.filter {
                (environment.isEmpty || $0.environment == environment)
                  && (m.search.isEmpty
                    || ($0.sha + $0.environment).localizedCaseInsensitiveContains(m.search))
              }, by: { $0.sha })
            ForEach(
              revisions.keys.sorted {
                (revisions[$0]?.first?.date ?? .distantPast)
                  > (revisions[$1]?.first?.date ?? .distantPast)
              }, id: \.self
            ) { sha in
              let events = revisions[sha] ?? []
              VStack(alignment: .leading, spacing: 10) {
                Text(r.id + " · " + String(sha.prefix(8))).font(.headline)
                if let number = events.first?.number { Text("Merged PR #" + String(number)) }
                ForEach(events.sorted { $0.date < $1.date }) { e in
                  HStack {
                    Image(systemName: "circle.fill").foregroundStyle(
                      e.failed ? Color.red : e.state == "SUCCESS" ? .mint : .orange)
                    Text(e.environment)
                    Text(e.state).font(.caption.bold())
                    Spacer()
                    Text(e.date, style: .relative)
                  }
                }
                if !m.demo, let url = URL(string: "https://github.com/" + r.id + "/deployments") {
                  Link("GitHub ↗", destination: url)
                }
              }.card()
            }
          }
          if all.isEmpty { Text(t("Nenhum resultado para estes filtros")) }
        }
      }.padding()
    }
  }
}
