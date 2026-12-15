import MateCore
import SwiftUI

struct CommandPalette: View {
  @ObservedObject var m: Monitor
  @State var query = ""
  @FocusState var focus: Bool
  func match(_ label: String) -> Bool {
    query.isEmpty || label.localizedCaseInsensitiveContains(query)
  }
  func close(_ tab: BoardTab) {
    m.palette = false
    m.navigate(tab)
  }
  var body: some View {
    VStack {
      HStack {
        Image(systemName: "magnifyingglass")
        TextField(l("Aba, projeto, PR ou workflow", "Tab, project, PR or workflow"), text: $query)
          .focused($focus).textFieldStyle(.plain)
        Button("Esc") { m.palette = false }.keyboardShortcut(.cancelAction)
      }
      Divider()
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 14) {
          ForEach(BoardTab.allCases.filter { match(t($0.rawValue)) }, id: \.self) { tab in
            Button(t(tab.rawValue)) { close(tab) }
          }
          if match(t("Atualizar agora")) {
            Button(t("Atualizar agora")) {
              m.refresh()
              m.palette = false
            }
          }
          if match(l("Apresentação", "Presentation")) {
            Button(l("Apresentação", "Presentation")) {
              m.palette = false
              m.privacy = true
            }
          }
          ForEach(m.visible) { r in
            if match(r.id) {
              Button(r.id) {
                m.filter = r.id
                m.palette = false
              }
            }
            ForEach(r.prs.filter { match("#" + String($0.id) + " " + $0.title) }) { pr in
              Button("#" + String(pr.id) + " · " + pr.title) {
                close(.pulls)
                m.filter = r.id
                m.search = "#" + String(pr.id)
              }
            }
            ForEach(
              r.runs.filter {
                match(
                  ($0.workflowName ?? "") + " " + ($0.displayTitle ?? "") + " "
                    + t($0.phase.rawValue))
              }.prefix(30)
            ) { run in
              Button((run.workflowName ?? "Action") + " · " + String(run.id)) {
                close(.actions)
                m.filter = r.id
                m.search = String(run.id)
              }
            }
          }
        }.buttonStyle(.plain)
      }
    }.padding().frame(width: 455, height: 390).onAppear { focus = true }
  }
}
struct RuleEditor: View {
  @ObservedObject var m: Monitor
  @State var invalid = false
  var body: some View {
    Section(l("Regras locais · aplicação imediata", "Local rules · immediate")) {
      Picker(l("Modo", "Mode"), selection: $m.rules.mode) {
        ForEach(Behavior.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }
      Text(
        l(
          "Focus destaca decisões. Silent silencia. Productivity resume a cada 30 min. Away acumula até você voltar.",
          "Focus highlights decisions. Silent mutes. Productivity summarizes every 30 min. Away collects until you return."
        )
      ).font(.caption)
      Toggle(
        l("Um alerta por decisão pessoal", "One alert per personal decision"),
        isOn: $m.rules.decisionAlerts)
      TextField(
        l("Ignorar workflows · separados por vírgula", "Ignore workflows · comma separated"),
        text: $m.rules.ignore)
      Stepper(
        l("Lembrar revisão após ", "Review reminder after ") + String(m.rules.hours) + " h",
        value: $m.rules.hours, in: 0...72)
      Button(
        m.rules.quietUntil > Date()
          ? l("Retomar alertas", "Resume alerts")
          : l("Reunião · pausar por 1 h", "Meeting · mute for 1 h")
      ) {
        m.rules.quietUntil =
          m.rules.quietUntil > Date() ? .distantPast : Date().addingTimeInterval(3600)
      }
      Toggle(l("Monitorar entregas", "Watch deployments"), isOn: $m.rules.deploy)
      Toggle(l("Ler eventos de agentes locais", "Read local agent events"), isOn: $m.rules.bridge)
      HStack {
        Button(l("Importar skin JSON", "Import JSON skin")) {
          let panel = NSOpenPanel()
          panel.allowedContentTypes = [.json]
          if panel.runModal() == .OK, let url = panel.url {
            do {
              let data = try Data(contentsOf: url)
              m.rules.skin = try RobotSkin.read(data)
              invalid = false
            } catch { invalid = true }
          }
        }
        if let skin = m.rules.skin {
          Text(skin.name)
          Button(t("Apagar")) { m.rules.skin = nil }
        }
        if invalid { Text(l("Skin inválida", "Invalid skin")).foregroundStyle(.red) }
      }
    }
  }
}
extension Dashboard {
  var tabs: some View {
    HStack(spacing: 3) {
      ForEach([BoardTab.now, .pulls, .actions, .deliveries, .agents, .insights], id: \.self) {
        tab in
        Button {
          m.navigate(tab)
        } label: {
          Text(t(tab.rawValue)).font(.system(size: 12, weight: m.tab == tab ? .bold : .medium))
            .lineLimit(1).minimumScaleFactor(0.8).padding(.vertical, 8).frame(maxWidth: .infinity)
            .foregroundStyle(m.tab == tab ? m.look.color : Color.secondary)
            .background(
              m.tab == tab ? m.look.color.opacity(0.12) : Color.clear,
              in: RoundedRectangle(cornerRadius: 8)
            )
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
    }.padding(.horizontal, 12).padding(.top, 10)
  }
  @ViewBuilder var content: some View {
    switch m.tab {
    case .now, .agents: Inbox(m: m)
    case .deliveries: DeliveryBoard(m: m)
    case .actions, .pulls: board(m.selected)
    case .insights:
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          PeriodPicker(m: m)
          ForEach(m.selected) { row in
            Text(row.id).font(.headline)
            if row.cachedWindow == m.period || m.demo {
              RunReport(runs: row.runs.filter { m.period.bounds().contains($0.createdAt) })
            } else {
              Text(t("Aguardando leitura…"))
            }
          }
        }.padding()
      }
    }
  }
}
struct AutomationEditor: View {
  @ObservedObject var m: Monitor
  @State private var repo = ""
  @State private var signal = Decision.Kind.fix
  @State private var effect = LocalRule.Effect.highlight
  var body: some View {
    Section(l("Regras por projeto · primeira correspondência", "Project rules · first match")) {
      Picker(l("Quando", "When"), selection: $signal) {
        ForEach(LocalRule.kinds, id: \.self) { k in Text(LocalRule.title(k)).tag(k) }
      }
      Picker(l("Projeto", "Project"), selection: $repo) {
        Text(t("Todos os projetos")).tag("")
        ForEach(m.rows) { r in Text(r.id).tag(r.id) }
      }
      Picker(l("Então", "Then"), selection: $effect) {
        ForEach(LocalRule.Effect.allCases, id: \.self) { e in Text(e.label).tag(e) }
      }
      Button(l("Adicionar regra", "Add rule")) {
        m.rules.automations.append(LocalRule(repository: repo, signal: signal, effect: effect))
      }
      ForEach(m.rules.automations) { rule in
        HStack {
          Text(
            [
              rule.repository.isEmpty ? t("Todos") : rule.repository, LocalRule.title(rule.signal),
              rule.effect.label,
            ].joined(separator: " · "))
          Spacer()
          Button(role: .destructive) {
            m.rules.automations.removeAll { $0.id == rule.id }
          } label: {
            Image(systemName: "minus.circle")
          }
        }
      }
    }
  }
}
