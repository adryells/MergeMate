import MateCore
import SwiftUI

struct Experience: Codable {
  var language = "pt"
  var theme = 0
  var accent = 0
  var robot = true
  var skin = 0
  var size = 1.0
  var opacity = 1.0
  var messages = true
  var reduced = false
  var sound = false
  var keys = false
  var voice = false
  var friendly = true
  var color: Color { [.teal, .indigo, .orange, .pink, .green][min(max(accent, 0), 4)] }
  static func load() -> Self {
    UserDefaults.standard.data(forKey: "experience").flatMap {
      try? JSONDecoder().decode(Self.self, from: $0)
    } ?? Experience()
  }
}
