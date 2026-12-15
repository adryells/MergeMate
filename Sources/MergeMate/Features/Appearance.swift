import MateCore
import SwiftUI

struct Appearance: View {
  @ObservedObject var m: Monitor
  var body: some View {
    Section(l("Aparência", "Appearance")) {
      Picker("Idioma / Language", selection: $m.look.language) {
        Text("Português").tag("pt")
        Text("English").tag("en")
      }
      Picker(l("Tema", "Theme"), selection: $m.look.theme) {
        Text(l("Sistema", "System")).tag(0)
        Text(l("Claro", "Light")).tag(1)
        Text(l("Escuro", "Dark")).tag(2)
      }.pickerStyle(.segmented)
      HStack {
        Text(l("Destaque", "Accent"))
        Spacer()
        ForEach(0..<5, id: \.self) { i in
          Button {
            m.look.accent = i
          } label: {
            Image(systemName: i == m.look.accent ? "checkmark.circle.fill" : "circle.fill").font(
              .title2
            ).foregroundStyle([Color.teal, .indigo, .orange, .pink, .green][i])
          }.buttonStyle(.plain)
        }
      }
      Toggle(
        l(
          "Atalhos globais · ⌃⌥M painel, ⌃⌥R atualizar",
          "Global shortcuts · ⌃⌥M dashboard, ⌃⌥R refresh"), isOn: $m.look.keys)
      Toggle(l("Sons de eventos", "Event sounds"), isOn: $m.look.sound)
    }
    Section(l("Companheiro", "Companion")) {
      Toggle(l("Mostrar robô no desktop", "Show desktop robot"), isOn: $m.look.robot)
      if m.look.robot {
        HStack {
          ForEach(0..<4, id: \.self) { i in
            Button {
              m.look.skin = i
            } label: {
              Bot(mood: .idle, skin: i).frame(width: 58, height: 58).background(
                m.look.skin == i ? m.look.color.opacity(0.22) : .clear,
                in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(.plain)
          }
        }
        Slider(value: $m.look.size, in: 0.6...1.55) { Text(l("Tamanho", "Size")) }
        Slider(value: $m.look.opacity, in: 0.35...1) { Text(l("Opacidade", "Opacity")) }
        Toggle(l("Balões de status", "Status bubbles"), isOn: $m.look.messages)
        Toggle(l("Personalidade divertida", "Playful personality"), isOn: $m.look.friendly)
        Toggle(l("Ler eventos em voz alta", "Speak events aloud"), isOn: $m.look.voice)
        Toggle(l("Reduzir movimento", "Reduce motion"), isOn: $m.look.reduced)
      }
    }
  }
}
