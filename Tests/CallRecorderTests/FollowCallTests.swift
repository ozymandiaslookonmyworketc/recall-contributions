import Testing
import Foundation
import CoreGraphics
import ScreenCaptureKit
@testable import CallRecorder

/// A browser call is filmed by its window. When another tab is in front, the video switches to the
/// call's picture-in-picture window, or to nothing, and back when the meeting tab is in front again.
@Suite struct FollowCallTests {
    let pats = ["meet.google.com", "Meet - ", "Google Meet", "Zoom Meeting"]
    /// Where a picture-in-picture window is on the screen.
    let box = CGRect(x: 100, y: 80, width: 400, height: 240)

    @Test func meetingTabInFrontFilmsTheWindow() {
        #expect(Recorder.screenTarget(title: "Meet - abc-defg-hij 🔊", patterns: pats, pip: (id: 7, frame: box)) == .call)
        #expect(Recorder.screenTarget(title: nil, patterns: pats, pip: nil) == .call)   // unreadable: leave it
    }

    @Test func otherTabFilmsThePictureInPictureOrNothing() {
        #expect(Recorder.screenTarget(title: "Inbox (3) - Gmail", patterns: pats, pip: (id: 42, frame: box)) == .pip(42, box))
        #expect(Recorder.screenTarget(title: "Inbox (3) - Gmail", patterns: pats, pip: nil) == .away)
    }

    // The target holds the picture-in-picture's place, so moving or resizing it films its new place.
    @Test func aMovedPictureInPictureIsFilmedAgain() {
        let moved = box.offsetBy(dx: 300, dy: 0)
        #expect(Recorder.ScreenTarget.pip(42, box) == Recorder.ScreenTarget.pip(42, box))
        #expect(Recorder.ScreenTarget.pip(42, box) != Recorder.ScreenTarget.pip(42, moved))
    }

    // Checked 4 times a second; the full window search only when it can change what is filmed.
    @Test func looksForThePictureInPictureOnlyNowAndThen() {
        #expect(Recorder.lookAgainAfter(.call) == 0)      // the tab just changed: look at once
        #expect(Recorder.lookAgainAfter(.away) == 0.5)    // no PiP yet: the browser opens it a moment later
        #expect(Recorder.lookAgainAfter(.away, awayFor: 1.5) == 0.5)
        #expect(Recorder.lookAgainAfter(.away, awayFor: 2) == 2)   // still none after 2 s: every 2 s from here
        #expect(Recorder.lookAgainAfter(.pip(3, box)) == 2)   // filming it: check now and then that it's still there
        #expect(Recorder.followInterval <= 250_000_000)   // another tab shows for a quarter second at most
    }

    // Once the meeting tab's title is known, another tab that merely looks like some meeting isn't the call.
    @Test func onlyTheMeetingTabItselfCounts() {
        let all = Config().browserMeetingTitles
        let meet = "Meet - abc-defg-hij 🔊"
        #expect(Recorder.meetCode(in: meet) == "abc-defg-hij")
        #expect(Recorder.meetCode(in: "meet.google.com/abc-defg-hij") == "abc-defg-hij")
        #expect(Recorder.meetCode(in: "Zoom Meeting") == nil)
        #expect(Recorder.meetCode(in: "Notes on the-best-day - Docs") == nil)
        let own = Recorder.patterns(for: meet, in: all)
        #expect(own.contains("Meet - ") && own.contains("Google Meet") && !own.contains("Zoom Meeting"))
        #expect(Set(Recorder.patterns(for: "Inbox (3) - Gmail", in: all)) == Set(all.keys))   // found by its address: any
        #expect(Recorder.isMeetingTab(meet, patterns: own, code: "abc-defg-hij"))
        #expect(!Recorder.isMeetingTab("Meet - xyz-defg-hij", patterns: own, code: "abc-defg-hij"))   // another room
        #expect(!Recorder.isMeetingTab("Google Meet help - Search", patterns: own, code: "abc-defg-hij"))
        #expect(!Recorder.isMeetingTab("Zoom Meeting notes - Docs", patterns: own, code: nil))   // another service's words
        #expect(Recorder.isMeetingTab("Meet – Weekly sync", patterns: own, code: nil))   // a named meeting has no code
        #expect(Recorder.isMeetingTab("Meet – Weekly sync", patterns: own, code: "abc-defg-hij"))   // retitled with the meeting's name
        #expect(Recorder.screenTarget(title: "Zoom Meeting notes - Docs", patterns: own, code: "abc-defg-hij", pip: nil) == .away)
    }

    @Test func findsThePictureInPictureWindow() {
        let wins: [(id: CGWindowID, layer: Int, title: String, size: CGSize)] = [
            (1, 0, "Meet - abc", CGSize(width: 1400, height: 900)),        // the meeting window itself
            (2, 0, "Inbox - Gmail", CGSize(width: 1200, height: 800)),     // an ordinary window
            (3, 3, "", CGSize(width: 400, height: 240)),                   // floating, small: PiP
            (4, 3, "", CGSize(width: 40, height: 20)),                     // a tiny floating bubble
            (5, 25, "", CGSize(width: 300, height: 200)),                  // a menu or status-level window
        ]
        #expect(Recorder.pipWindow(wins, except: 1) == 3)
        #expect(Recorder.pipWindow([(9, 0, "Picture in Picture", CGSize(width: 480, height: 270))], except: 1) == 9)
        #expect(Recorder.pipWindow(Array(wins.prefix(2)), except: 1) == nil)
    }

    // A native app (WhatsApp, Zoom): only its call window is filmed, not its other windows.
    let wa = ["voice call", "video call", "שיחה קולית"]

    @Test func findsTheNativeCallWindow() {
        let wins: [(id: CGWindowID, layer: Int, title: String, frame: CGRect)] = [
            (1, 0, "WhatsApp", CGRect(x: 0, y: 0, width: 1200, height: 800)),                          // the chat list
            (2, 0, "\u{200E}Dana Levi - WhatsApp voice call", CGRect(x: 100, y: 50, width: 360, height: 640)),
            (3, 3, "\u{200E}Dana Levi - WhatsApp voice call", CGRect(x: 0, y: 0, width: 360, height: 640)),  // floating: not it
            (4, 0, "Video Call", CGRect(x: 0, y: 0, width: 60, height: 40)),                             // too small
        ]
        let found = Recorder.callWindow(wins, patterns: wa)
        #expect(found?.id == 2)
        #expect(found?.frame == CGRect(x: 100, y: 50, width: 360, height: 640))
        #expect(Recorder.callWindow([(5, 0, "\u{200F}שיחה קולית עם דנה", CGRect(x: 0, y: 0, width: 400, height: 600))], patterns: wa)?.id == 5)
        #expect(Recorder.callWindow(Array(wins.prefix(1)), patterns: wa) == nil)
        #expect(Recorder.callWindow([(6, 0, "Zoom Meeting", CGRect(x: 0, y: 0, width: 1280, height: 720)),
                                     (7, 0, "Zoom Workplace", CGRect(x: 0, y: 0, width: 1400, height: 900))],
                                    patterns: ["Zoom Meeting", "Zoom Webinar"])?.id == 6)
    }

    // WhatsApp in a language whose titles aren't listed: its call window is the one window whose
    // title starts with a direction mark.
    @Test func findsWhatsAppsCallWindowByItsMark() {
        let wins: [(id: CGWindowID, layer: Int, title: String, frame: CGRect)] = [
            (1, 0, "WhatsApp", CGRect(x: 0, y: 0, width: 1200, height: 800)),
            (2, 0, "\u{200E}Dana Levi - llamada de voz", CGRect(x: 100, y: 50, width: 360, height: 640)),
        ]
        #expect(Recorder.callWindow(wins, patterns: wa) == nil)                              // not without byMark
        #expect(Recorder.callWindow(wins, patterns: wa, byMark: true)?.id == 2)
        #expect(Recorder.callWindow(Array(wins.prefix(1)), patterns: wa, byMark: true) == nil)
        // Two marked windows: can't tell, so not guessed.
        let two: [(id: CGWindowID, layer: Int, title: String, frame: CGRect)] = wins + [(3, 0, "\u{200F}Dana", CGRect(x: 0, y: 0, width: 400, height: 600))]
        #expect(Recorder.callWindow(two, patterns: wa, byMark: true) == nil)
        // A listed title still wins.
        let listed: [(id: CGWindowID, layer: Int, title: String, frame: CGRect)] =
            wins + [(4, 0, "\u{200E}Dana Levi - WhatsApp voice call", CGRect(x: 0, y: 0, width: 400, height: 600))]
        #expect(Recorder.callWindow(listed, patterns: wa, byMark: true)?.id == 4)
        #expect(Recorder.marksCallWindow("net.whatsapp.WhatsApp") && Recorder.marksCallWindow("desktop.WhatsApp"))
        #expect(!Recorder.marksCallWindow("us.zoom.xos"))
    }

    @Test func nativeVideoFollowsTheCallWindow() {
        let r = CGRect(x: 10, y: 20, width: 360, height: 640), strip = CGRect(x: 0, y: 0, width: 300, height: 200)
        #expect(Recorder.nativeTarget(found: (2, r), floating: nil, seen: false) == .window(2, r))
        #expect(Recorder.nativeTarget(found: nil, floating: nil, seen: false) == .app)            // never seen: the app
        #expect(Recorder.nativeTarget(found: nil, floating: (9, strip), seen: false) == .app)     // a floating panel doesn't end that
        #expect(Recorder.nativeTarget(found: nil, floating: nil, seen: true) == .away)            // hidden: film nothing
        #expect(Recorder.nativeTarget(found: nil, floating: (9, strip), seen: true) == .window(9, strip))   // Zoom sharing
        #expect(Recorder.nativeTarget(found: (2, r), floating: (9, strip), seen: true) == .window(2, r))
        let wins: [(id: CGWindowID, layer: Int, title: String, frame: CGRect)] = [
            (1, 0, "Zoom Workplace", CGRect(x: 0, y: 0, width: 1200, height: 800)),
            (9, 3, "", strip), (10, 3, "", CGRect(x: 0, y: 0, width: 400, height: 40)),   // the share toolbar: too thin
            (11, 5, "", CGRect(x: 0, y: 0, width: 1920, height: 1080)),                   // a screen-sized share border
        ]
        #expect(Recorder.floatingWindow(wins)?.id == 9)
        #expect(Recorder.floatingWindow(Array(wins.prefix(1))) == nil)
    }

    @Test func areaStaysOnItsDisplay() {
        let main = CGRect(x: 0, y: 0, width: 1440, height: 900), right = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
        #expect(Recorder.area(of: CGRect(x: 1540, y: 100, width: 300, height: 200), on: right) == CGRect(x: 100, y: 100, width: 300, height: 200))
        // Across two screens: the part on this one only.
        #expect(Recorder.area(of: CGRect(x: 1340, y: 100, width: 400, height: 200), on: right) == CGRect(x: 0, y: 100, width: 300, height: 200))
        #expect(Recorder.area(of: CGRect(x: -100, y: -50, width: 300, height: 200), on: main) == CGRect(x: 0, y: 0, width: 200, height: 150))
        #expect(Recorder.bestDisplay(for: CGRect(x: 1340, y: 100, width: 400, height: 200), in: [main, right]) == 1)
        #expect(Recorder.bestDisplay(for: CGRect(x: 5000, y: 0, width: 10, height: 10), in: [main, right]) == nil)
    }

    // Stopping the capture from macOS's own screen-recording control is a stop by hand.
    @Test func aStopFromMacOSIsTheOwners() {
        #expect(Recorder.isUserStop(NSError(domain: SCStreamErrorDomain, code: SCStreamError.Code.userStopped.rawValue)))
        #expect(!Recorder.isUserStop(NSError(domain: SCStreamErrorDomain, code: SCStreamError.Code.failedToStart.rawValue)))
        #expect(!Recorder.isUserStop(NSError(domain: NSCocoaErrorDomain, code: SCStreamError.Code.userStopped.rawValue)))
    }

    @Test func plainTitleDropsHiddenMarks() {
        #expect(Recorder.plainTitle("\u{200E}Dana - WhatsApp voice call") == "Dana - WhatsApp voice call")
    }
}
