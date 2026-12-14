import Testing
import Foundation
@testable import CallRecorder

/// The Connections card reads pipeline/integrations.py's lines; only plain ids reach a command line.
@Suite struct IntegrationsTests {
    @Test func parsesLinesAndSkipsJunk() {
        let out = """
        {"id": "notion", "group": "Where calls go", "name": "Notion", "what": "x", "state": "on", "detail": "files", "action": "claude", "button": "Change…"}
        not json
        {"id": "Bad Id; rm -rf", "name": "x", "state": "on"}
        {"id": "google-calendar", "group": "Who", "name": "Google Calendar", "state": "weird", "action": "shell", "button": "Run"}
        """
        let list = Integration.parse(Data(out.utf8))
        #expect(list.map(\.id) == ["notion", "google-calendar"])
        #expect(list[0].state == .on && list[0].action == "claude" && list[0].button == "Change…")
        // An unknown state is "unknown"; an unknown action gets no button.
        #expect(list[1].state == .unknown && list[1].action == "" && list[1].button == "")
    }

    @Test func validIDs() {
        #expect(Integration.validID("lookup-tools"))
        #expect(Integration.validID("other"))
        #expect(!Integration.validID(""))
        #expect(!Integration.validID("-x"))
        #expect(!Integration.validID("a'b"))
        #expect(!Integration.validID("a b"))
        #expect(!Integration.validID(String(repeating: "a", count: 41)))
    }

    @Test func appCheckFillsInUnknown() {
        let line = #"{"id": "join-card", "group": "g", "name": "Join card", "state": "unknown", "detail": "reads the Mac's Calendar app", "action": "claude", "button": "Connect…", "app_check": "calendar"}"#
        let i = Integration.parse(Data(line.utf8))[0]
        let allowed = MainModel.Check(id: "calendar", title: "Calendars", ok: true, detail: "Join card reads Work", fix: "")
        let denied = MainModel.Check(id: "calendar", title: "Calendars", ok: false, detail: "needed for the Join card", fix: "calendar")
        #expect(i.resolved([allowed]).state == .on && i.resolved([allowed]).button == "Change…")
        #expect(i.resolved([denied]).state == .problem)
        #expect(i.resolved([]).state == .unknown)
    }

    // Before the setup check has looked at the connectors, Notion isn't shown as connected.
    @Test func aConnectorIsNotGreenBeforeTheCheck() {
        let line = #"{"id": "notion", "group": "g", "name": "Notion", "state": "on", "detail": "files to your team database", "action": "claude", "button": "Change…"}"#
        let i = Integration.parse(Data(line.utf8))[0]
        #expect(i.connector == "Notion")
        #expect(i.unverified(checked: false).state == .unknown)
        #expect(i.unverified(checked: false).detail.hasPrefix("not checked yet"))
        #expect(i.unverified(checked: true).state == .on)
        // Something that needs no connector is what it says it is.
        let folder = Integration.parse(Data(#"{"id": "folder", "name": "Notes folder", "state": "on"}"#.utf8))[0]
        #expect(folder.unverified(checked: false).state == .on)
    }

    @Test func connectorsAreKnownOnlyFromAFreshCheck() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        func file(_ at: Double) -> Data { Data(#"{"checked": \#(at), "servers": {"claude.ai Notion": true}}"#.utf8) }
        #expect(IntegrationsModel.connectorsKnown(file(2_000_000_000 - 3600), now: now, provider: "claude"))
        #expect(!IntegrationsModel.connectorsKnown(file(2_000_000_000 - 3600), now: now, provider: "openai"))   // another AI's check
        #expect(!IntegrationsModel.connectorsKnown(file(2_000_000_000 - 8 * 86400), now: now, provider: "claude"))
        #expect(!IntegrationsModel.connectorsKnown(nil, now: now, provider: "claude"))
        #expect(!IntegrationsModel.connectorsKnown(Data("not json".utf8), now: now))
    }

    // A fresh user has connected nothing: what is on by default (the brief, web lookup, follow-up
    // drafts) isn't counted.
    @Test func onlyRealConnectionsAreCounted() {
        let out = """
        {"id": "notion", "name": "Notion", "state": "off"}
        {"id": "linkedin", "name": "LinkedIn connections", "state": "off"}
        {"id": "web-lookup", "name": "Web lookup", "state": "on"}
        {"id": "follow-up", "name": "Follow-up email", "state": "on"}
        {"id": "brief", "name": "Brief", "state": "on"}
        {"id": "folder", "name": "Notes folder", "state": "on"}
        {"id": "new-thing", "name": "New", "state": "on", "feature": true}
        """
        let n = Integration.connected(Integration.parse(Data(out.utf8)))
        #expect(n.on == 1 && n.of == 3)
    }
}
