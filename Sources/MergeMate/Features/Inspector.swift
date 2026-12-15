import Charts
import MateCore
import SwiftUI

struct PeriodPicker: View {
  @ObservedObject var m: Monitor
  @State private var open = false
  @State private var dates = WindowRange()
  var body: some View {
    Menu {
      ForEach([1, 3, 7, 30], id: \.self) { d in
        Button(d == 1 ? "24 h" : String(d) + l(" dias", " days")) {
          m.changeWindow(WindowRange(days: d))
        }
      }
      Button(l("Personalizado…", "Custom…")) {
        dates = m.period
        open = true
      }
    } label: {
      Label(
        m.period.days == 0
          ? short(m.period.from) + " – " + short(m.period.to)
          : m.period.days == 1 ? "24 h" : String(m.period.days) + l(" dias", " days"),
        systemImage: "calendar")
    }
    .fixedSize().popover(isPresented: $open) {
      VStack {
        DatePicker(
          l("De", "From"), selection: $dates.from, in: ...Date(), displayedComponents: .date)
        DatePicker(
          l("Até", "Through"), selection: $dates.to, in: ...Date(), displayedComponents: .date)
        Button(l("Aplicar", "Apply")) {
          dates.days = 0
          open = false
          m.changeWindow(dates)
        }.disabled(
          Calendar.current.compare(dates.from, to: dates.to, toGranularity: .day)
            == .orderedDescending
        ).buttonStyle(.borderedProminent)
      }.padding()
    }
  }
  func short(_ date: Date) -> String { date.formatted(.dateTime.day().month()) }
}
struct RunReport: View {
  let runs: [Run]
  var body: some View {
    let stat = RunStats(runs)
    let days = Dictionary(grouping: runs) { Calendar.current.startOfDay(for: $0.createdAt) }
    let total = stat.success + stat.failure
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label(l("Histórico de CI", "CI history"), systemImage: "chart.bar.fill").font(.headline)
        Spacer()
        Text(String(stat.total) + l(" execuções", " runs"))
      }
      HStack {
        Text("✓ " + String(stat.success)).foregroundStyle(.green)
        Text("× " + String(stat.failure)).foregroundStyle(.red)
        Spacer()
        Text(
          total > 0
            ? (Double(stat.success) / Double(total)).formatted(
              .percent.precision(.fractionLength(1))) + l(" de sucesso", " success") : "—"
        ).help(
          l("Sucessos sobre sucessos e falhas", "Successes divided by successes plus failures"))
        if let avg = stat.average {
          Text(
            " · " + l("Média ", "Avg ")
              + Duration.seconds(avg).formatted(.time(pattern: .hourMinuteSecond)))
        }
      }
      Chart {
        ForEach(days.keys.sorted(), id: \.self) { day in
          let counts = RunStats(days[day] ?? [])
          BarMark(x: .value("Day", day, unit: .day), y: .value("Success", counts.success))
            .foregroundStyle(.green)
          BarMark(x: .value("Day", day, unit: .day), y: .value("Failed", counts.failure))
            .foregroundStyle(.red)
        }
      }.frame(height: 104)
      Text(
        l(
          "Por criação · média da criação à última atualização, só sucessos e falhas",
          "By creation date · average creation to last update for successes and failures")
      ).font(.caption).foregroundStyle(.secondary)
    }.card()
  }
}
struct CheckList: View {
  let pr: PR
  let fallback: URL
  let demo: Bool
  @ViewBuilder func row(_ check: Check) -> some View {
    let title = check.title.isEmpty ? "Check" : check.title
    HStack {
      Image(systemName: check.issue ? "xmark.octagon.fill" : "circle.fill").font(.caption2)
        .foregroundStyle(check.phase.color)
      if demo {
        Text(title)
      } else {
        Link(title, destination: check.destination ?? fallback).foregroundStyle(
          check.issue ? check.phase.color : .primary)
      }
      Spacer()
      if let result = pr.classification(check) {
        Text(result.required ? l("Obrigatório", "Required") : l("Opcional", "Optional")).font(
          .caption)
      }
      Text(t(check.phase.rawValue)).foregroundStyle(check.phase.color)
      if !demo { Image(systemName: "arrow.up.right").foregroundStyle(.secondary) }
    }.font(.callout.weight(check.issue ? .semibold : .regular))
  }
  var body: some View {
    let all = pr.statusCheckRollup ?? []
    let failures = all.filter { $0.issue }
    let rest = pr.groupedChecks.map { $0.filter { !$0.issue } }.filter { !$0.isEmpty }
    if !failures.isEmpty {
      VStack(alignment: .leading, spacing: 5) {
        ForEach(failures.indices, id: \.self) { i in row(failures[i]) }
      }.padding(8).background(Color.red.opacity(0.085), in: RoundedRectangle(cornerRadius: 7))
    }
    if !rest.isEmpty {
      let passed = all.filter { $0.phase == .ok }.count
      let ignored = all.filter { $0.phase == .skipped }.count
      let label = l(
        "\(passed) passaram · \(ignored) ignorados · Outros checks (\(all.count-failures.count))",
        "\(passed) passed · \(ignored) skipped · Other checks (\(all.count-failures.count))")
      DisclosureGroup(label) {
        ForEach(rest.indices, id: \.self) { i in
          let group = rest[i]
          if group.count == 1 {
            row(group[0])
          } else {
            DisclosureGroup(group[0].title + " × " + String(group.count)) {
              ForEach(group.indices, id: \.self) { j in row(group[j]) }
            }
          }
        }
      }.font(.caption).foregroundStyle(.secondary)
    }
  }
}
extension Dashboard {
  func relative(_ date: Date) -> String {
    let f = RelativeDateTimeFormatter()
    f.locale = Locale(identifier: Language.english ? "en_US" : "pt_BR")
    f.unitsStyle = .abbreviated
    return f.localizedString(for: date, relativeTo: Date())
  }

  @ViewBuilder func headline(_ title: String, _ url: URL) -> some View {
    if m.demo {
      Text(title).fontWeight(.semibold)
    } else {
      Link(title, destination: url).fontWeight(.semibold).foregroundStyle(.primary)
    }
  }
  func pullCard(_ pr: PR, _ repo: Repo) -> some View {
    let url = URL(string: "https://github.com/" + repo.id + "/pull/" + String(pr.id))!
    return VStack(alignment: .leading, spacing: 7) {
      HStack {
        Text(repo.id).foregroundStyle(.secondary)
        Text("#" + String(pr.id)).monospacedDigit()
        StarButton(m: m, key: repo.id + "/pull/" + String(pr.id))
        if pr.requested {
          Text(l("Revisão solicitada", "Review requested")).foregroundStyle(.orange)
        }
        Spacer()
        if let date = pr.updatedAt { Text(relative(date)).foregroundStyle(.secondary) }
      }.font(.caption)
      headline(pr.title, url).font(.system(size: 15))
      Text(
        [
          pr.isDraft == true ? l("Rascunho", "Draft") : l("Aberto", "Open"),
          pr.author.map { "@" + $0.login }, pr.headRefName,
        ].compactMap { $0 }.joined(separator: "  ·  ")
      ).font(.callout).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
      HStack {
        Label(t(pr.review), systemImage: "person.crop.circle").foregroundStyle(
          pr.reviewDecision == "CHANGES_REQUESTED" ? Color.red : Color.primary)
        Spacer()
        Text("CI").font(.caption.bold())
        pr.ci.badge
      }
      if pr.mergeable == "CONFLICTING" || pr.mergeStateStatus == "DIRTY" {
        Label(
          l("Conflito de merge", "Merge conflict"), systemImage: "exclamationmark.triangle.fill"
        ).foregroundStyle(.red)
      }
      if pr.mergeStateStatus == "BEHIND" {
        Text(l("Branch desatualizada", "Branch behind base")).foregroundStyle(.orange)
      }
      if pr.policy?.complete != true || pr.validationFailed {
        Text(l("Requisitos não confirmados", "Requirements unverified")).font(.caption)
          .foregroundStyle(.orange)
      }
      if pr.policy?.auto == true || pr.policy?.queued == true {
        Text(pr.policy?.queued == true ? l("Fila de merge", "Merge queue") : "Auto-merge")
      }
      if pr.mergeStateStatus == "BLOCKED" && pr.metric != .blocked {
        Text(
          l("GitHub bloqueou o merge · confira as regras", "GitHub blocked merge · verify rules")
        ).font(.caption)
      }
      if let card = repo.decisions().first(where: { $0.number == pr.id }) {
        HStack {
          Button(l("Preparar contexto", "Prepare context")) { m.contextItem = card }
          Menu(m.rules.following[card.id] ?? l("Seguir", "Follow")) {
            ForEach(
              ["Codex", "Claude Code", "Copilot", "Cursor", "Gemini CLI", "Manual"], id: \.self
            ) { agent in Button(agent) { m.rules.following[card.id] = agent } }
            Button(l("Parar de seguir", "Unfollow")) { m.rules.following[card.id] = nil }
          }.fixedSize()
        }.controlSize(.small)
      }
      CheckList(pr: pr, fallback: url.appendingPathComponent("checks"), demo: m.demo)
    }.card()
  }
  var controls: some View {
    HStack {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      TextField(
        l("Buscar título, branch, workflow ou #PR", "Search title, branch, workflow or #PR"),
        text: $m.search
      ).textFieldStyle(.plain)
      if !m.search.isEmpty {
        Button {
          m.search = ""
        } label: {
          Image(systemName: "xmark.circle.fill")
        }.buttonStyle(.plain)
      }
      if m.tab == .actions {
        if !m.recentFailures { PeriodPicker(m: m) }
        Button {
          m.stats.toggle()
        } label: {
          Image(systemName: m.stats ? "chart.bar.fill" : "chart.bar")
        }.help(l("Histórico e estatísticas", "History and statistics"))
      }
      if m.tab != .deliveries {
        Menu {
          Picker(l("Ordenar", "Sort"), selection: $m.order) {
            Text(l("Recentes", "Newest")).tag(0)
            Text(l("Antigos", "Oldest")).tag(1)
            Text(l("Problemas primeiro", "Problems first")).tag(2)
          }
        } label: {
          Image(systemName: "arrow.up.arrow.down")
        }.fixedSize()
      }
    }.padding(8).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
      .padding(.horizontal, 12).padding(.top, 8)
  }
}
