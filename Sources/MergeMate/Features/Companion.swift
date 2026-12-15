import MateCore
import SwiftUI

enum Mood: CaseIterable {
  case idle, working, waiting, worried, approved, celebrate, offline, sleeping
}

struct Bot: View {
  let mood: Mood
  var skin = 0
  var time: Double = 0
  var custom: RobotSkin?
  var body: some View {
    Canvas { c, size in
      c.scaleBy(x: size.width / 160, y: size.height / 160)
      let ink = Color(red: 0.045, green: 0.085, blue: 0.145)
      let shell =
        custom.map { $0.color($0.shell) }
        ?? [
          Color(red: 0.89, green: 0.98, blue: 0.98), Color(red: 0.81, green: 0.76, blue: 1),
          Color(red: 1, green: 0.8, blue: 0.44), Color(red: 0.31, green: 0.39, blue: 0.52),
        ][skin]
      let accent =
        custom.map { $0.color($0.accent) }
        ?? [Color.mint, Color.purple, Color.orange, Color.cyan][skin]
      let led: Color =
        mood == .worried
        ? .red
        : mood == .waiting ? .yellow : mood == .celebrate || mood == .approved ? .green : .mint
      let tired = mood == .sleeping || mood == .offline
      let happy = mood == .approved || mood == .celebrate
      let fast = sin(time * 11)
      let bob = sin(time * 3)
      func round(
        _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ color: Color,
        _ border: Double = 0
      ) {
        let p = Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
        c.fill(p, with: .color(color))
        if border > 0 { c.stroke(p, with: .color(ink), lineWidth: border) }
      }
      func line(_ points: [CGPoint], _ color: Color, _ width: Double) {
        var p = Path()
        p.addLines(points)
        c.stroke(
          p, with: .color(color),
          style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
      }
      round(42, 147, 76, 7, 4, .black.opacity(0.17))
      c.translateBy(x: 0, y: tired ? 5 : happy ? -6 + 6 * bob : 2 * bob)
      for side in [-1.0, 1.0] {
        let x = 80 + side * 18
        round(x - 12, 126, 24, 15, 7, accent, 4)
        let lift = happy ? -31 + 5 * fast : mood == .working ? side * fast * 7 : 0
        line(
          [CGPoint(x: 80 + side * 21, y: 106), CGPoint(x: 80 + side * 43, y: 119 + lift)], ink, 11)
        round(80 + side * 44 - 9, 109 + lift, 18, 22, 9, shell, 4)
      }
      round(53, 94, 54, 39, 14, shell, 4)
      round(66, 105, 28, 17, 8, ink)
      round(71, 111, 9 + (bob + 1) * 4, 5, 2, led)
      c.translateBy(x: 80, y: 64)
      c.rotate(by: .radians(tired ? 0.11 : mood == .worried ? -0.12 : 0.034 * bob))
      c.translateBy(x: -80, y: -64)
      line([CGPoint(x: 80, y: 32), CGPoint(x: 80 + 4 * bob, y: 14)], ink, 5)
      round(73 + 4 * bob, 8, 14, 14, 7, led, 3)
      round(14, 54, 132, 30, 11, accent, 4)
      round(24, 28, 112, 72, 26, shell, 5)
      round(34, 39, 92, 51, 19, ink)
      round(48, 44, 44, 3, 1.5, .white.opacity(0.09))
      for side in [-1.0, 1.0] {
        let x = 80 + side * 20 + (mood == .waiting ? bob * 6 : 0)
        if tired || (time + 2).truncatingRemainder(dividingBy: 4) < 0.15 {
          round(x - 7, 64, 14, 4, 2, led)
        } else if happy || mood == .worried {
          line(
            [
              CGPoint(x: x - 6, y: 64), CGPoint(x: x, y: happy ? 57 : 69), CGPoint(x: x + 6, y: 64),
            ], led, 4)
        } else {
          round(x - 5, 54, 10, 17, 5, led)
        }
        round(x - 7, 75, 14, 3, 1.5, accent.opacity(0.38))
      }
      line(
        [
          CGPoint(x: 74, y: 73), CGPoint(x: 80, y: mood == .worried ? 69 : 77),
          CGPoint(x: 86, y: 73),
        ], led, 3)
      if mood == .working {
        round(44, 118, 72, 15, 5, ink)
        for i in 0..<7 {
          round(49 + Double(i) * 9, 123, 6, 4, 1, Int(time * 12) % 7 == i ? .white : accent)
        }
      }
      if mood == .celebrate {
        for i in 0..<15 {
          let n = Double(i)
          round(
            (n * 61).truncatingRemainder(dividingBy: 155),
            (time * 78 + n * 19).truncatingRemainder(dividingBy: 135), 4, 7, 2,
            [Color.orange, .pink, .mint][i % 3])
        }
      }
      if tired || mood == .waiting || mood == .worried {
        let glyph = tired ? (mood == .offline ? "×" : "z") : mood == .waiting ? "…" : "!"
        c.draw(
          Text(glyph).font(.system(size: 26, weight: .black, design: .rounded)).foregroundColor(
            led), at: CGPoint(x: 139, y: 25 + bob * 3))
      }
    }.aspectRatio(1, contentMode: .fit)
  }
}
struct Companion: View {
  @ObservedObject var m: Monitor
  @Environment(\.accessibilityReduceMotion) var reduced
  let open: () -> Void
  var mood: Mood {
    if m.sleeping || m.rules.mode == .away { return .sleeping }
    if m.privacy { return .idle }
    if !m.warning.isEmpty || m.rows.contains(where: { !$0.issues.isEmpty }) { return .offline }
    if let event = m.eventMood { return event }
    let mine = m.rows.map { $0.scoped(to: "@me", me: m.me) }
    if mine.contains(where: { $0.runs.contains { $0.phase == .running } }) { return .working }
    if mine.contains(where: { $0.runs.contains { $0.phase == .waiting } }) { return .waiting }
    if mine.contains(where: { $0.prs.contains { $0.metric == .blocked } }) { return .worried }
    if mine.contains(where: { $0.prs.contains { $0.metric == .ready } }) { return .celebrate }
    return .idle
  }
  var body: some View {
    let current = mood
    let quiet = reduced || m.look.reduced
    VStack(spacing: 0) {
      if !m.bubble.isEmpty && m.look.messages && !m.privacy {
        Text(m.bubble).font(.system(size: 12, weight: .semibold, design: .rounded)).lineLimit(2)
          .padding(9).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13))
      }
      TimelineView(
        .animation(
          minimumInterval: 1 / 16, paused: quiet || !m.look.robot || m.privacy || m.rows.isEmpty)
      ) { ctx in
        let time = quiet ? 0 : ctx.date.timeIntervalSinceReferenceDate
        Bot(
          mood: current == .idle && time.truncatingRemainder(dividingBy: 45) > 35
            ? .sleeping : current, skin: m.look.skin, time: time, custom: m.rules.skin)
      }.frame(width: 112 * m.look.size, height: 112 * m.look.size)
        .overlay(RobotHit(open: open))
        .contextMenu { Button(l("Ocultar robô", "Hide robot")) { m.look.robot = false } }
        .accessibilityLabel("MergeMate").help(
          l("Clique para abrir ou arraste para mover", "Click to open or drag to move"))
    }.frame(width: m.robotSize.width, height: m.robotSize.height, alignment: .bottom).opacity(
      m.look.opacity)
  }
}
struct RobotHit: NSViewRepresentable {
  let open: () -> Void
  final class Hit: NSView {
    var action: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
      let point = NSEvent.mouseLocation
      window?.performDrag(with: event)
      let end = NSEvent.mouseLocation
      if hypot(end.x - point.x, end.y - point.y) < 4 { action?() }
    }
  }
  func makeNSView(context: Context) -> Hit { Hit() }
  func updateNSView(_ view: Hit, context: Context) { view.action = open }
}
