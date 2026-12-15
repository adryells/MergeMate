import SwiftUI

@MainActor enum Artwork {
  static func save<V: View>(_ view: V, _ file: String, _ scale: Double = 1) {
    let render = ImageRenderer(content: view)
    render.scale = scale
    let bitmap = NSBitmapImageRep(cgImage: render.cgImage!)
    try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: file))
  }
  static func capture<V: View>(_ view: V, _ file: String) {
    let host = NSHostingView(rootView: view)
    let win = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 670, height: 848), styleMask: [.borderless],
      backing: .buffered, defer: false)
    win.contentView = host
    win.setContentSize(NSSize(width: 670, height: 848))
    win.appearance = NSAppearance(named: .darkAqua)
    win.display()
    RunLoop.current.run(until: Date().addingTimeInterval(0.5))
    host.layoutSubtreeIfNeeded()
    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: file))
  }
  static func generate() {
    let m = Monitor()
    m.demo = true
    m.me = "nova"
    m.settings = false
    m.rows = Demo.rows()
    m.order = 2
    m.user = "@me"
    m.filter = ""
    m.look = Experience(language: "en")
    m.period = WindowRange()
    m.options = Options()
    m.navigate(.now)
    capture(Dashboard(m: m), "docs/now.png")
    m.navigate(.deliveries)
    capture(Dashboard(m: m), "docs/deliveries.png")
    m.navigate(.agents)
    capture(Dashboard(m: m), "docs/agents.png")
    m.navigate(.pulls)
    capture(Dashboard(m: m), "docs/pulls.png")
    m.navigate(.actions)
    m.stats = true
    capture(Dashboard(m: m), "docs/actions.png")
    let bg = LinearGradient(
      colors: [
        Color(red: 0.09, green: 0.22, blue: 0.32), Color(red: 0.035, green: 0.055, blue: 0.12),
      ], startPoint: .topLeading, endPoint: .bottomTrailing)
    save(
      ZStack {
        RoundedRectangle(cornerRadius: 98).fill(bg).frame(width: 452, height: 452)
        Bot(mood: .idle).frame(width: 423, height: 423)
      }.frame(width: 512, height: 512), "docs/icon.png", 2)
    for i in 0..<150 {
      let j = i / 30
      let labels = [
        "Running checks", "Required test failed", "Prepare context", "New commit passed",
        "Ready to merge",
      ]
      let moods: [Mood] = [.working, .worried, .waiting, .approved, .celebrate]
      let colors: [Color] = [.cyan, .red, .orange, .mint, .green]
      let banner = HStack(spacing: 25) {
        Bot(mood: moods[j], time: Double(i) / 10).frame(width: 174, height: 174)
        VStack(alignment: .leading, spacing: 11) {
          Text("MergeMate").font(.system(size: 38, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
          Text("orbit/studio    /    PR #1042").font(.system(size: 15, design: .monospaced))
            .foregroundStyle(.white.opacity(0.7))
          HStack {
            Circle().fill(colors[j]).frame(width: 10, height: 10)
            Text(labels[j]).font(.system(size: 21, weight: .semibold)).foregroundStyle(colors[j])
          }
        }.frame(width: 302, alignment: .leading)
      }.frame(width: 640, height: 220).background(bg)
      save(banner, "build/frames/" + String(format: "%03d", i) + ".png")
    }
  }
}
