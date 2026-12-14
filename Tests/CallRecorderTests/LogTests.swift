import Testing
import Foundation
@testable import CallRecorder

/// What the app's log keeps out.
@Suite struct LogTests {
    @Test func meetingPasscodesAreNotLogged() {
        #expect(Log.redact("meeting address: https://us02web.zoom.us/j/81234567890?pwd=AbCdEf123.1 joined")
                == "meeting address: https://us02web.zoom.us/j/81234567890?pwd=… joined")
        #expect(Log.redact("https://teams.live.com/meet/9312345678901?p=XyZ12abc") == "https://teams.live.com/meet/9312345678901?p=…")
        #expect(Log.redact("https://example.zoom.us/w/123?tk=abc.def&PWD=secret#x") == "https://example.zoom.us/w/123?tk=…&PWD=…#x")
        #expect(Log.redact("'https://x.example/j/1?passcode=123456'") == "'https://x.example/j/1?passcode=…'")
        // Nothing else changes.
        #expect(Log.redact("https://meet.google.com/abc-defg-hij?authuser=0") == "https://meet.google.com/abc-defg-hij?authuser=0")
        #expect(Log.redact("pwd=1 outside an address") == "pwd=1 outside an address")
    }

    // The value goes, the punctuation after it stays.
    @Test func punctuationAfterThePasscodeStays() {
        #expect(Log.redact("joined https://zoom.us/j/81234567890?pwd=x1y2, then left") == "joined https://zoom.us/j/81234567890?pwd=…, then left")
        #expect(Log.redact("(https://zoom.us/j/81234567890?pwd=x1y2).") == "(https://zoom.us/j/81234567890?pwd=…).")
        #expect(Log.redact("https://acme.webex.com/meet/dana?p=abc;") == "https://acme.webex.com/meet/dana?p=…;")
        #expect(Log.redact("https://teams.microsoft.com/v2/?meetingjoin=true#/meet/123?p=Sec then") == "https://teams.microsoft.com/v2/?meetingjoin=true#/meet/123?p=… then")
        #expect(Log.redact("https://zoom.us:443/j/1?p=abc") == "https://zoom.us:443/j/1?p=…")
    }

    // A call found by its tab is logged with the tab's address: a Whereby room key, a Webex
    // meeting token and a Jitsi token (after the #) are secrets like a passcode.
    @Test func roomKeysAndTokensAreNotLogged() {
        #expect(Log.redact("call detected: Whereby 'https://whereby.com/room?roomKey=eyJhbGciOi.J9'") == "call detected: Whereby 'https://whereby.com/room?roomKey=…'")
        #expect(Log.redact("https://acme.webex.com/acme/j.php?MTID=m0123456789abcdef&x=1") == "https://acme.webex.com/acme/j.php?MTID=…&x=1")
        #expect(Log.redact("https://meet.jit.si/room#jwt=eyJ0eXAi.abc.def, then") == "https://meet.jit.si/room#jwt=…, then")
        #expect(Log.redact("https://meet.jit.si/room#config.startWithAudioMuted=true&jwt=abc") == "https://meet.jit.si/room#config.startWithAudioMuted=true&jwt=…")
        #expect(Log.redact("https://zoom.us/j/1#pwd=abc") == "https://zoom.us/j/1#pwd=…")
    }

    // `p=` is a passcode only on a meeting service's address: a Notion page's p= stays for debugging.
    @Test func notionPageIdIsKept() {
        let notion = "https://www.notion.so/Calls-0123?v=1&p=4567abcd&pm=s"
        #expect(Log.redact(notion) == notion)
        #expect(Log.redact("https://teams.microsoft.com/meet/123?a=1&p=Secret9.") == "https://teams.microsoft.com/meet/123?a=1&p=….")
    }

    @Test func emailAddressesKeepOnlyTheirDomain() {
        #expect(Log.redact("calendar: invite from dana.cohen+x@acme.co.il, then") == "calendar: invite from …@acme.co.il, then")
        #expect(Log.redact("guests <a@b.com>; c_d@e.org") == "guests <…@b.com>; …@e.org")
        #expect(Log.redact("no address @here or a@b") == "no address @here or a@b")
        #expect(Log.redact("josé@acme.com and dana%40acme.com") == "…@acme.com and …@acme.com")
    }

    @Test func onlyRealFailuresAreErrors() {
        #expect(PipelineExit.failed.isFailure && PipelineExit.transcribeFailed.isFailure && PipelineExit.partway.isFailure)
        #expect(!PipelineExit.filed.isFailure && !PipelineExit.deferred.isFailure && !PipelineExit.asking.isFailure
                && !PipelineExit.busy.isFailure && !PipelineExit.waitingOtherMac.isFailure)
        #expect("\(PipelineExit.deferred)" == "deferred")
    }

    @Test func lastLogLineSkipsBlankLines() throws {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("log-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: u) }
        try Data("=== start\nwhisper failed: no model\n\n  \n".utf8).write(to: u)
        #expect(Processor.lastLogLine(u) == "whisper failed: no model")
        #expect(Processor.lastLogLine(u.appendingPathExtension("missing")) == "")
        try Data((String(repeating: "x", count: 9000) + "\nend").utf8).write(to: u)
        #expect(Processor.lastLogLine(u) == "end")
        try Data("--- 17:03:28 transcribing\ntranscription failed\n=== 2026-12-14 17:04:00 +0200 exit 11 after 32 s\n".utf8).write(to: u)
        #expect(Processor.lastLogLine(u) == "transcription failed")
    }
}
