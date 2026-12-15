import AppKit
import ApplicationServices
import Carbon

/// Sends ⌘V to the frontmost app. lx's panel never activates, so after it closes the app
/// that was in front still has focus. Posting keys needs Accessibility permission.
enum Paster {
  /// Asks for Accessibility the first time; until it is granted, the clip only lands on
  /// the clipboard.
  static func paste() {
    let options =
      [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    guard AXIsProcessTrustedWithOptions(options) else {
      log.info("paste: no Accessibility permission, left the clip on the clipboard")
      return
    }
    // Give the panel a moment to go so the keys reach the app's own window.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
      let source = CGEventSource(stateID: .combinedSessionState)
      let v = keyCode(for: "v") ?? 0x09
      for down in [true, false] {
        let event = CGEvent(keyboardEventSource: source, virtualKey: v, keyDown: down)
        event?.flags = .maskCommand
        event?.post(tap: .cghidEventTap)
      }
    }
  }

  /// The key that types `character` with ⌘ in the current layout: on Dvorak, V isn't where
  /// it is on QWERTY, unless the layout switches to QWERTY while ⌘ is held.
  private static func keyCode(for character: Character) -> CGKeyCode? {
    guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
      let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
    else { return nil }
    let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
    return data.withUnsafeBytes { bytes -> CGKeyCode? in
      guard let layout = bytes.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else {
        return nil
      }
      for code in 0..<128 {
        var dead: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = UCKeyTranslate(
          layout, UInt16(code), UInt16(kUCKeyActionDown), UInt32((cmdKey >> 8) & 0xFF),
          UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, chars.count,
          &length, &chars)
        if status == noErr, length == 1,
          String(utf16CodeUnits: chars, count: 1).lowercased() == String(character)
        {
          return CGKeyCode(code)
        }
      }
      return nil
    }
  }
}
