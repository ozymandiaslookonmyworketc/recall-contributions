import AppKit
import Carbon
import Foundation

/// A shortcut from the settings file, such as "ctrl+E", "⌃⌥R" or "F5".
/// Keys are matched by their place on the keyboard, so a shortcut works in any keyboard layout
/// (Hebrew included); the letter names the key on a US keyboard.
struct Shortcut: Equatable {
    struct Mods: OptionSet, Hashable {
        let rawValue: Int
        static let control = Mods(rawValue: 1), option = Mods(rawValue: 2), command = Mods(rawValue: 4), shift = Mods(rawValue: 8)
    }
    var mods: Mods
    /// "E", "5" or "F5".
    var key: String

    /// nil for "" or "off" (the shortcut is turned off) and for anything that isn't a shortcut.
    /// A letter or digit needs at least one modifier besides Shift: alone it would stop that key from typing.
    init?(_ text: String) {
        var s = text.trimmingCharacters(in: .whitespaces)
        var m: Mods = []
        let symbols: [(Character, Mods)] = [("⌃", .control), ("⌥", .option), ("⌘", .command), ("⇧", .shift)]
        while let c = s.first, let hit = symbols.first(where: { $0.0 == c }) { m.insert(hit.1); s.removeFirst() }
        var parts = s.split(separator: "+", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let last = parts.popLast(), !last.isEmpty else { return nil }
        for p in parts {
            switch p.lowercased() {
            case "ctrl", "control", "⌃": m.insert(.control)
            case "opt", "option", "alt", "⌥": m.insert(.option)
            case "cmd", "command", "⌘": m.insert(.command)
            case "shift", "⇧": m.insert(.shift)
            case "": continue
            default: return nil
            }
        }
        let k = last.uppercased()
        guard Self.keyCodes[k] != nil else { return nil }
        if !k.hasPrefix("F") || k.count == 1 { guard !m.subtracting(.shift).isEmpty else { return nil } }
        mods = m; key = k
    }

    var keyCode: Int { Self.keyCodes[key]! }

    /// One of the Mac's own shortcuts, which a recorder's shortcut would take from every app: ⌘ and a
    /// letter or digit (copy, paste, quit), ⌘⇧ and a letter (redo, new folder), and the screenshot
    /// keys ⌘⇧3 to ⌘⇧6. The same rule as cfg.py's shortcut_standard (⌘⇧1 is free).
    var isMacStandard: Bool {
        guard mods.contains(.command), mods.isSubset(of: [.command, .shift]),
              key.count == 1, let c = key.first else { return false }
        if c.isLetter { return true }
        return c.isNumber && (!mods.contains(.shift) || "3456".contains(c))
    }

    /// "⌃E", "⌃⌥R", "F5": how menus and the docs write it.
    var label: String {
        (mods.contains(.control) ? "⌃" : "") + (mods.contains(.option) ? "⌥" : "") +
        (mods.contains(.shift) ? "⇧" : "") + (mods.contains(.command) ? "⌘" : "") + key
    }

    var carbonModifiers: UInt32 {
        var r = 0
        if mods.contains(.control) { r |= controlKey }
        if mods.contains(.option) { r |= optionKey }
        if mods.contains(.command) { r |= cmdKey }
        if mods.contains(.shift) { r |= shiftKey }
        return UInt32(r)
    }

    /// Shows the shortcut on a menu item.
    func apply(to item: NSMenuItem) {
        if key.count > 1, let n = Int(key.dropFirst()) {
            item.keyEquivalent = String(Character(UnicodeScalar(NSF1FunctionKey + n - 1)!))
        } else {
            item.keyEquivalent = key.lowercased()
        }
        var f: NSEvent.ModifierFlags = []
        if mods.contains(.control) { f.insert(.control) }
        if mods.contains(.option) { f.insert(.option) }
        if mods.contains(.command) { f.insert(.command) }
        if mods.contains(.shift) { f.insert(.shift) }
        item.keyEquivalentModifierMask = f
    }

    /// Virtual key codes (US layout positions).
    static let keyCodes: [String: Int] = {
        var d: [String: Int] = [
            "A": 0x00, "S": 0x01, "D": 0x02, "F": 0x03, "H": 0x04, "G": 0x05, "Z": 0x06, "X": 0x07, "C": 0x08, "V": 0x09,
            "B": 0x0B, "Q": 0x0C, "W": 0x0D, "E": 0x0E, "R": 0x0F, "Y": 0x10, "T": 0x11, "O": 0x1F, "U": 0x20, "I": 0x22,
            "P": 0x23, "L": 0x25, "J": 0x26, "K": 0x28, "N": 0x2D, "M": 0x2E,
            "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "5": 0x17, "6": 0x16, "7": 0x1A, "8": 0x1C, "9": 0x19, "0": 0x1D,
        ]
        let f = [0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D, 0x67, 0x6F, 0x69, 0x6B, 0x71, 0x6A, 0x40, 0x4F, 0x50, 0x5A]
        for (i, c) in f.enumerated() { d["F\(i + 1)"] = c }
        return d
    }()
}

/// How far back a live Explain or Summarize listens. Pressing again soon after the last press, or
/// soon after its answer appeared (within `window` seconds of either), doubles it: 1 min, 2 min,
/// 4 min… up to `limit`. Anything later starts over.
struct Lookback {
    let base: Double
    let limit: Double
    var window: Double = 15
    private(set) var seconds = 0.0
    private(set) var lastPress = Date.distantPast
    /// When the last press that counted was made (not moved by `answered`).
    private(set) var lastKey = Date.distantPast

    /// Presses closer together than this are one press: a double tap, a bouncing key or a key held a
    /// little long. Nobody has read the card yet, so they must not double the lookback.
    static let bounce: TimeInterval = 0.5

    init(base: Double, limit: Double, window: Double = 15) { self.base = base; self.limit = limit; self.window = window }

    /// Whether this press continues the previous one (and so doubles it).
    func continues(at now: Date) -> Bool { seconds > 0 && now.timeIntervalSince(lastPress) <= window }

    /// Whether a press made at `pressed` is the same press as the last one (see `bounce`).
    func isBounce(_ pressed: Date) -> Bool {
        seconds > 0 && abs(pressed.timeIntervalSince(lastKey)) < Self.bounce
    }

    /// The answer to the last press just appeared: the window to press again starts over from now,
    /// so there's time to read it first.
    mutating func answered(at now: Date = Date()) { if seconds > 0, now > lastPress { lastPress = now } }

    /// `again`: whether this press continues the last one (default: within the window).
    mutating func press(at now: Date = Date(), again: Bool? = nil) -> Double {
        seconds = (again ?? continues(at: now)) && seconds > 0 ? min(seconds * 2, limit) : base
        lastPress = now
        lastKey = now
        return seconds
    }
}

/// "1 min", "30 s", "1.5 min".
func lookbackLabel(_ seconds: Double) -> String {
    if seconds < 60 { return "\(Int(seconds)) s" }
    let m = seconds / 60
    return m == m.rounded() ? "\(Int(m)) min" : String(format: "%.1f min", m)
}

/// Global shortcuts. Carbon hot keys work while any app (the call) is in front and need no
/// Accessibility permission. Each one can be set again (or taken away) at any time.
enum Hotkey {
    /// Each is given the moment its key went down (it may run a little later, on the main thread).
    private static var actions: [UInt32: (Date) -> Void] = [:]
    private static var refs: [UInt32: EventHotKeyRef] = [:]
    private static var current: [UInt32: Shortcut] = [:]
    private static var installed = false

    /// Sets several at once: every key that changes is let go first, so two shortcuts can trade keys.
    static func setAll(_ list: [(id: UInt32, shortcut: Shortcut?, name: String, run: (Date) -> Void)]) {
        for e in list where current[e.id] != e.shortcut {
            if let r = refs.removeValue(forKey: e.id) { UnregisterEventHotKey(r) }
        }
        for e in list { set(id: e.id, e.shortcut, name: e.name, e.run) }
    }

    /// Gives shortcut `id` to `shortcut` (nil takes it away). Does nothing when it is already so.
    static func set(id: UInt32, _ shortcut: Shortcut?, name: String, _ run: @escaping (Date) -> Void) {
        actions[id] = run
        if current[id] == shortcut && (shortcut == nil || refs[id] != nil) { return }
        if let r = refs.removeValue(forKey: id) { UnregisterEventHotKey(r) }
        current[id] = shortcut
        guard let shortcut else { return }
        install()
        var ref: EventHotKeyRef?
        let hid = EventHotKeyID(signature: OSType(0x4352_4543), id: id)  // "CREC"
        let st = RegisterEventHotKey(UInt32(shortcut.keyCode), shortcut.carbonModifiers, hid, GetApplicationEventTarget(), 0, &ref)
        if st == noErr, let ref { refs[id] = ref }
        Log.write(st == noErr ? "shortcut \(shortcut.label) (\(name)) registered"
                              : "shortcut \(shortcut.label) (\(name)) unavailable (\(st)), another app may use it; use the menu")
    }

    private static func install() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            let st = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                       nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            guard st == noErr, hk.signature == OSType(0x4352_4543), Hotkey.actions[id] != nil else { return OSStatus(eventNotHandledErr) }
            let pressed = Date()
            // Through the run loop rather than the main queue: work queued on the main queue is
            // then not held up while the menu this may open is showing.
            RunLoop.main.perform(inModes: [.common]) { Hotkey.actions[id]?(pressed) }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
