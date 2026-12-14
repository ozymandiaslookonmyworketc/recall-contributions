import Testing
import Foundation
@testable import CallRecorder

/// Shortcuts from the settings file, and the lookback that doubles on back-to-back presses.
@Suite struct ShortcutTests {
    @Test func parsesWhatTheSettingsFileSays() {
        #expect(Shortcut("ctrl+E")?.label == "⌃E")
        #expect(Shortcut("⌃⌥R")?.label == "⌃⌥R")
        #expect(Shortcut("Control + Option + r")?.label == "⌃⌥R")
        #expect(Shortcut("cmd+shift+1")?.label == "⇧⌘1")
        #expect(Shortcut("F5")?.label == "F5")
        #expect(Shortcut("ctrl+E")?.keyCode == 0x0E)
        #expect(Shortcut("ctrl+S")?.keyCode == 0x01)
    }

    @Test func refusesWhatWouldStopTyping() {
        for bad in ["", "off", "E", "shift+E", "ctrl+", "hyper+E", "ctrl+F21", "ctrl+Enter"] {
            #expect(Shortcut(bad) == nil, "\(bad)")
        }
    }

    /// The same cases as test_cfg.py's test_check_refuses_the_macs_own_shortcuts.
    @Test func knowsTheMacsOwnShortcuts() {
        for text in ["cmd+V", "⌘C", "cmd+Q", "cmd+1", "cmd+shift+Z", "cmd+shift+4"] {
            #expect(Shortcut(text)?.isMacStandard == true, "\(text)")
        }
        for text in ["cmd+shift+1", "cmd+opt+V", "ctrl+cmd+C", "ctrl+V", "cmd+F5", "ctrl+E", "F5"] {
            #expect(Shortcut(text)?.isMacStandard == false, "\(text)")
        }
    }

    @Test func aMacShortcutInTheSettingsFallsBackToTheDefault() {
        var c = Config()
        c.shortcuts = ["explain": "cmd+C", "summarize": "cmd+shift+4", "menu": "cmd+shift+1"]
        #expect(c.shortcut("explain")?.label == "⌃E")
        #expect(c.shortcut("summarize")?.label == "⌃S")
        #expect(c.shortcut("menu")?.label == "⇧⌘1")       // not one of the Mac's: kept
    }

    @Test func settingsFallBackPerName() {
        var c = Config()
        c.shortcuts = ["explain": "ctrl+opt+E"]
        #expect(c.shortcut("explain")?.label == "⌃⌥E")
        #expect(c.shortcut("summarize")?.label == "⌃S")   // left out: its default
        c.shortcuts["menu"] = ""
        #expect(c.shortcut("menu") == nil)                 // "" turns it off
    }

    @Test func backToBackPressesDoubleTheLookback() {
        var lb = Lookback(base: 60, limit: 960, window: 10)
        let t = Date(timeIntervalSince1970: 1_000_000)
        #expect(lb.press(at: t) == 60)
        #expect(lb.press(at: t + 4) == 120)
        #expect(lb.press(at: t + 12) == 240)      // within 10 s of the last press, not the first
        #expect(lb.press(at: t + 15) == 480)
        #expect(lb.press(at: t + 16) == 960)
        #expect(lb.press(at: t + 17) == 960)      // no further back than the audio kept
        #expect(lb.press(at: t + 40) == 60)       // a pause starts over
    }

    @Test func anAnswerGivesTimeToReadBeforePressingAgain() {
        var lb = Lookback(base: 60, limit: 960, window: 15)
        let t = Date(timeIntervalSince1970: 1_000_000)
        #expect(lb.press(at: t) == 60)
        lb.answered(at: t + 12)                   // the summary appeared 12 s later
        #expect(lb.press(at: t + 25) == 120)      // 13 s after it appeared: still "again"
        #expect(lb.press(at: t + 60) == 60)
    }

    @Test func aBouncingKeyIsOnePress() {
        var lb = Lookback(base: 60, limit: 960, window: 15)
        let t = Date(timeIntervalSince1970: 1_000_000)
        #expect(!lb.isBounce(t))                  // nothing pressed yet
        #expect(lb.press(at: t) == 60)
        #expect(lb.isBounce(t + 0.2))             // a double tap or a key repeat: the caller ignores it
        #expect(!lb.isBounce(t + 0.8))            // a second press: doubles
        lb.answered(at: t + 5)
        #expect(!lb.isBounce(t + 5.1))            // right after the answer appeared: a real press
    }

    @Test func lookbackLabels() {
        #expect(lookbackLabel(30) == "30 s")
        #expect(lookbackLabel(60) == "1 min")
        #expect(lookbackLabel(240) == "4 min")
    }
}

/// Waiting on a teammate's Mac that is still filing the same call.
@Suite struct WaitScheduleTests {
    @Test func looksSoonAtFirstThenLessOftenThenStops() {
        let mins = (0..<13).map { Processor.waitBeforeRecheck(after: $0).map { Int($0 / 60) } }
        #expect(mins.prefix(6).map { $0! } == [3, 5, 10, 15, 20, 30])
        #expect(mins[11] == 30)
        #expect(mins[12] == nil)
        #expect(mins.prefix(12).reduce(0) { $0 + $1! } < 5 * 60)   // gives up within ~4 h
    }
}
