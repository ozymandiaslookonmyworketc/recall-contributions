import Testing
import Foundation
@testable import CallRecorder

/// The "What's new" notes: their files, which ones are new, and remembering them as shown.
@Suite struct WhatsNewTests {
    private func tempDir() -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("whatsnew-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func parsesTitleAndBody() {
        let e = WhatsNew.parse(name: "2026-12-08-join-card.md", text: "\n# Join meetings in one click\nA card shows before\n  each meeting.\n")
        #expect(e?.title == "Join meetings in one click")
        #expect(e?.body == "A card shows before each meeting.")
        #expect(e?.date != nil)
    }

    @Test func refusesOtherShapes() {
        #expect(WhatsNew.parse(name: "join-card.md", text: "# Title") == nil)
        #expect(WhatsNew.parse(name: "2026-12-08-Join Card.md", text: "# Title") == nil)
        #expect(WhatsNew.parse(name: "2026-13-40-x.md", text: "# Title") == nil)
        #expect(WhatsNew.parse(name: "2026-12-08-x.md", text: "No title line") == nil)
        #expect(WhatsNew.parse(name: "2026-12-08-x.md", text: "#   \nbody") == nil)
    }

    @Test func loadsNewestFirstAndSkipsTheReadme() throws {
        let d = tempDir(); defer { try? FileManager.default.removeItem(at: d) }
        try "# Older".write(to: d.appendingPathComponent("2026-12-01-older.md"), atomically: true, encoding: .utf8)
        try "# Newer".write(to: d.appendingPathComponent("2026-12-08-newer.md"), atomically: true, encoding: .utf8)
        try "# Also newer".write(to: d.appendingPathComponent("2026-12-08-also.md"), atomically: true, encoding: .utf8)
        try "# What's new\nhow to write one".write(to: d.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
        try "not a note".write(to: d.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
        #expect(WhatsNew.load(from: d).map(\.title) == ["Also newer", "Newer", "Older"])
        #expect(WhatsNew.load(from: d.appendingPathComponent("missing")).isEmpty)
    }

    @Test func unseenAndMarkSeen() throws {
        let d = tempDir(); defer { try? FileManager.default.removeItem(at: d) }
        let file = d.appendingPathComponent("whats-new-seen")
        let a = WhatsNew.parse(name: "2026-12-01-a.md", text: "# A")!, b = WhatsNew.parse(name: "2026-12-08-b.md", text: "# B")!
        // Never kept a list (an install from before notes): everything is new.
        #expect(WhatsNew.seen(at: file) == nil)
        #expect(WhatsNew.unseen([b, a], seen: nil).map(\.id) == [b.id, a.id])
        WhatsNew.markSeen([a.id], at: file)
        #expect(WhatsNew.unseen([b, a], seen: WhatsNew.seen(at: file)).map(\.id) == [b.id])
        WhatsNew.markSeen([b.id], at: file)
        #expect(WhatsNew.seen(at: file) == [a.id, b.id])
        #expect(WhatsNew.unseen([b, a], seen: WhatsNew.seen(at: file)).isEmpty)
        // An empty list (all removed) is still a list: nothing old comes back as new.
        try "".write(to: file, atomically: true, encoding: .utf8)
        #expect(WhatsNew.seen(at: file) == [])
    }

    @Test func summarySaysHowManyMore() {
        let a = WhatsNew.parse(name: "2026-12-08-a.md", text: "# Join card")!, b = WhatsNew.parse(name: "2026-12-08-b.md", text: "# Alerts")!
        #expect(WhatsNew.summary([a]) == "Join card")
        #expect(WhatsNew.summary([a, b]) == "Join card, and 1 more")
        #expect(WhatsNew.summary([]) == "")
    }

    /// The notes shipped in the repo all parse (a broken one would silently not show).
    @Test func repoNotesParse() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../whats-new").standardized
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".md") && $0 != "README.md" }
        #expect(!names.isEmpty)
        #expect(WhatsNew.load(from: dir).count == names.count)
    }

    // A fresh install has nothing to catch up on; an install from before notes gets them as new.
    @Test func onlyAFreshInstallStartsWithEveryNoteSeen() {
        #expect(WhatsNew.isFresh(seen: nil, firstRunDone: false))
        #expect(!WhatsNew.isFresh(seen: nil, firstRunDone: true))       // updating from before notes
        #expect(!WhatsNew.isFresh(seen: [], firstRunDone: false))       // already kept a list
        #expect(!WhatsNew.isFresh(seen: ["2026-12-08-x.md"], firstRunDone: true))
    }
}
