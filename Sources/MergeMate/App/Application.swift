import AVFoundation
import MateCore
import SwiftUI
import UserNotifications

final class EditingPanel: NSPanel {
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
      let key = event.charactersIgnoringModifiers,
      let action = ["v": "paste:", "c": "copy:", "x": "cut:", "a": "selectAll:", "z": "undo:"][key],
      NSApp.sendAction(NSSelectorFromString(action), to: nil, from: self)
    {
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
}

@MainActor final class Delegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
  let model = Monitor()
  var item: NSStatusItem!
  var panel: NSPanel!
  var summary: NSPanel!
  var robot: NSPanel!
  let speech = AVSpeechSynthesizer()
  let shortcuts = Shortcuts()
  func configureRobot() {
    let host = NSHostingView(
      rootView: Companion(
        m: model,
        open: { [weak self] in
          NSApp.activate()
          self?.showDetails()
        }))
    robot = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 220, height: 244),
      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    robot.level = .floating
    robot.hidesOnDeactivate = false
    robot.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    robot.isOpaque = false
    robot.backgroundColor = .clear
    robot.hasShadow = false
    host.sizingOptions = []
    robot.contentView = host
    if let frame = NSScreen.main?.visibleFrame {
      robot.setFrameOrigin(NSPoint(x: frame.maxX - 228, y: frame.minY + 24))
    }
    robot.setFrameAutosaveName("MateRobot")
    model.speak = { [weak self] text in
      guard let self else { return }
      let line = AVSpeechUtterance(string: text)
      line.voice = AVSpeechSynthesisVoice(language: Language.english ? "en-US" : "pt-BR")
      self.speech.stopSpeaking(at: .immediate)
      self.speech.speak(line)
    }
    shortcuts.callback = { [weak self] id in
      if id == 0 { self?.toggle() } else { self?.model.refresh() }
    }
  }
  func configureSummary() {
    let view = FloatingSummary(
      m: model,
      open: { [weak self] metric in
        guard let self else { return }
        self.model.settings = false
        self.model.search = ""
        self.model.stats = false
        self.model.navigate(
          metric.map { $0.isPR ? .pulls : .actions } ?? self.model.tab, metric: metric)
        NSApp.activate()
        self.showDetails()
      },
      hide: { [weak self] in
        self?.summary.orderOut(nil)
        UserDefaults.standard.set(true, forKey: "summaryHidden")
      })
    let host = NSHostingView(rootView: view)
    summary = NSPanel(
      contentRect: NSRect(origin: .zero, size: host.fittingSize),
      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    summary.level = .floating
    summary.hidesOnDeactivate = false
    summary.isMovableByWindowBackground = true
    summary.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    summary.isOpaque = false
    summary.backgroundColor = .clear
    summary.hasShadow = true
    host.wantsLayer = true
    host.layer?.cornerRadius = 14
    host.layer?.masksToBounds = true
    summary.contentView = host
    if let frame = NSScreen.main?.visibleFrame {
      summary.setFrameTopLeftPoint(
        NSPoint(x: frame.maxX - summary.frame.width - 18, y: frame.maxY - 20))
    }
    summary.setFrameAutosaveName("FloatingOverview")
    model.showSummary = { [weak self] in
      UserDefaults.standard.removeObject(forKey: "summaryHidden")
      self?.summary.orderFrontRegardless()
      self?.arrange()
    }
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    UNUserNotificationCenter.current().delegate = self
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.target = self
    item.button?.action = #selector(toggle)
    panel = EditingPanel(
      contentRect: NSRect(x: 0, y: 0, width: 460, height: 640),
      styleMask: [.titled, .closable, .resizable, .utilityWindow], backing: .buffered, defer: false)
    panel.title = "MergeMate"
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.contentView = NSHostingView(rootView: Dashboard(m: model))
    panel.setContentSize(
      NSSize(width: 650, height: min(750, (NSScreen.main?.visibleFrame.height ?? 700) - 50)))
    panel.center()
    panel.setFrameAutosaveName("MonitorPanel")
    configureSummary()
    configureRobot()
    model.render = { [weak self] in self?.update() }
    let args = CommandLine.arguments.dropFirst()
    if args.first == "--add-repos",
      let names = repositories(model.options.repos + Array(args.dropFirst()))
    {
      var options = model.options
      options.repos = names
      model.save(options, loginAtStart: model.login)
    }
    if args.contains("--demo") { model.toggleDemo() }
    update()
    let center = NSWorkspace.shared.notificationCenter
    for name in [
      NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
    ] {
      center.addObserver(self, selector: #selector(leaveDesk), name: name, object: nil)
    }
    for name in [
      NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification,
    ] {
      center.addObserver(self, selector: #selector(returnDesk), name: name, object: nil)
    }
    model.start()
    if args.contains("--demo") || args.first == "--show" || args.first == "--add-repos"
      || model.settings || model.options.pin
    {
      DispatchQueue.main.async { self.showDetails() }
    }
  }
  @objc func leaveDesk() { model.sleeping = true }
  @objc func returnDesk() {
    guard model.sleeping else { return }
    model.sleeping = false
    model.refresh()
    Task {
      while model.busy { try? await Task.sleep(for: .seconds(1)) }
      model.report()
    }
  }
  func update() {
    let look = model.look
    NSApp.appearance =
      look.theme == 0 ? nil : NSAppearance(named: look.theme == 1 ? .aqua : .darkAqua)
    if !shortcuts.configure(look.keys) {
      model.notice = l("Atalho já em uso", "Shortcut already in use")
    }
    if model.quiet || !look.voice { speech.stopSpeaking(at: .immediate) }
    let old = robot.frame
    let size = model.robotSize
    if old.size != size {
      var frame = NSRect(
        x: old.midX - size.width / 2, y: old.minY, width: size.width, height: size.height)
      if let bounds = robot.screen?.visibleFrame {
        frame.origin.x = min(max(frame.minX, bounds.minX), bounds.maxX - size.width)
        frame.origin.y = min(max(frame.minY, bounds.minY), bounds.maxY - size.height)
      }
      robot.setFrame(frame, display: true)
    }
    if model.privacy || !look.robot || model.rows.isEmpty {
      robot.orderOut(nil)
    } else if !robot.isVisible {
      robot.orderFrontRegardless()
    }
    if model.rows.isEmpty || model.privacy {
      summary.orderOut(nil)
    } else if !summary.isVisible && !UserDefaults.standard.bool(forKey: "summaryHidden") {
      summary.orderFrontRegardless()
    }
    panel.level = model.options.pin ? .floating : .normal
    if model.privacy {
      item.button?.title = ""
      item.button?.image = NSImage(
        systemSymbolName: "eye.slash", accessibilityDescription: "MergeMate")
      return
    }
    item.button?.image = NSImage(
      systemSymbolName: model.failed ? "exclamationmark.triangle.fill" : "play.circle",
      accessibilityDescription: "MergeMate")
    item.button?.title =
      " \(model.active)"
      + (!model.warning.isEmpty || model.rows.contains { !$0.issues.isEmpty } ? " !" : "")
  }
  func arrange() {
    guard !model.privacy, let screen = panel.screen?.visibleFrame else { return }
    let width = panel.frame.width
    let start = panel.frame.minX
    let obstacles = [summary, robot].compactMap { $0 }.filter {
      $0.isVisible && screen.intersects($0.frame)
    }.map(\.frame)
    guard obstacles.contains(where: { $0.intersects(panel.frame) }) else { return }
    var offsets: [CGFloat] = []
    for rect in obstacles {
      offsets.append(rect.minX - width - 12)
      offsets.append(rect.maxX + 12)
    }
    offsets.sort { abs(start - $0) < abs(start - $1) }
    for x in offsets where x >= screen.minX && x + width <= screen.maxX {
      var target = panel.frame
      target.origin.x = x
      if !obstacles.contains(where: { $0.intersects(target) }) {
        panel.setFrameOrigin(target.origin)
        return
      }
    }
    // If the floating windows straddle the center, reserve a column on the right.
    let column = obstacles.map(\.width).max() ?? 0
    if width + column + 12 <= screen.width {
      let x = screen.minX + (screen.width - width - column - 12) / 2
      panel.setFrameOrigin(NSPoint(x: x, y: panel.frame.minY))
      if summary.isVisible {
        summary.setFrameOrigin(NSPoint(x: x + width + 12, y: screen.maxY - summary.frame.height))
      }
      if robot.isVisible { robot.setFrameOrigin(NSPoint(x: x + width + 12, y: screen.minY)) }
    }
  }
  func showDetails() {
    panel.makeKeyAndOrderFront(nil)
    arrange()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [weak self] in self?.arrange() }
  }
  @objc func toggle() {
    if panel.isVisible {
      panel.orderOut(nil)
    } else {
      NSApp.activate()
      showDetails()
    }
  }
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions { [.banner, .sound] }
}
@main struct Main {
  @MainActor static func main() {
    let app = NSApplication.shared
    #if ARTWORK
      Artwork.generate()
    #else
      let delegate = Delegate()
      app.delegate = delegate
      app.setActivationPolicy(.accessory)
      withExtendedLifetime(delegate) { app.run() }
    #endif
  }
}
