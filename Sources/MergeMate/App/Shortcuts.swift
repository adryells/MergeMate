import AppKit
import Carbon
import MateCore

@MainActor final class Shortcuts {
  var keys = [EventHotKeyRef]()
  var handler: EventHandlerRef?
  var callback: ((UInt32) -> Void)?
  func configure(_ enabled: Bool) -> Bool {
    if !enabled {
      for key in keys { UnregisterEventHotKey(key) }
      keys = []
      return true
    }
    if !keys.isEmpty { return true }
    if handler == nil {
      var spec = EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      InstallEventHandler(
        GetApplicationEventTarget(),
        { _, event, _ in
          var id = EventHotKeyID()
          guard
            GetEventParameter(
              event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
              nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr
          else { return OSStatus(eventNotHandledErr) }
          let number = id.id
          DispatchQueue.main.async { (NSApp.delegate as? Delegate)?.shortcuts.callback?(number) }
          return noErr
        }, 1, &spec, nil, &handler)
    }
    for (i, code) in [kVK_ANSI_M, kVK_ANSI_R].enumerated() {
      var key: EventHotKeyRef?
      let result = RegisterEventHotKey(
        UInt32(code), UInt32(controlKey | optionKey),
        EventHotKeyID(signature: 0x4d4d_4154, id: UInt32(i)), GetApplicationEventTarget(), 0, &key)
      guard result == noErr, let key else {
        _ = configure(false)
        return false
      }
      keys.append(key)
    }
    return true
  }
}
