import Foundation
import Testing
@testable import CallRecorder

struct CallConversationTests {
    private func entry(_ name: String = "first") -> CallSearch.Entry {
        let call = CallItem(id: URL(fileURLWithPath: "/synthetic/" + name), title: "Excluded title", app: "",
                            state: .filed, callType: "project", place: "Team", hasReview: false)
        return CallSearch.Entry(call: call, oneLine: "Review " + name, people: ["Excluded guest"], subjects: ["Launch"])
    }

    @Test func excludesPersonalAndUnfiledCalls() {
        var row = entry()
        for kind in ["", " Personal ", "PERSONAL", "empty", "private", "confidential", "personal_meeting", "skipped"] {
            row.call.callType = kind
            #expect(CallSource(row) == nil)
        }
        row.call.callType = "project"
        for state: CallState in [.asking, .recording, .filing, .notFiled, .duplicate, .kept] {
            row.call.state = state
            #expect(CallSource(row) == nil)
        }
    }

    @Test func checksCurrentFolderAndExcerpts() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dir = root.appendingPathComponent("fixture", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        func write(_ name: String, _ text: String) throws {
            try Data(text.utf8).write(to: dir.appendingPathComponent(name))
        }
        try write("meta.json", "{}")
        try write(".filed", "")
        try write("result.json", #"{"filed":true,"call_type":"project","one_line":"Launch"}"#)
        let row = CallSearch.entry(CallItem.item(dir))
        let source = try #require(CallSource(row))
        #expect(source.current(root: root, live: nil))
        #expect(!source.current(root: root, live: dir))
        #expect(!source.current(root: dir, live: nil))
        try write("notes.json", #"{"subjects":[{"title":"Changed"}]}"#)
        #expect(!source.current(root: root, live: nil))
        try write("notes.json", "{}")
        try write(".personal-decision", "private")
        #expect(CallSource(CallSearch.entry(CallItem.item(dir))) == nil)
        #expect(!source.current(root: root, live: nil))
    }

    @Test func rejectsConflictingMetadataAndLinkedSources() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dir = root.appendingPathComponent("fixture", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let result = #"{"filed":true,"call_type":"project","one_line":"Launch","destination":"shared"}"#
        let files = ["meta.json": "{}", ".filed": "", "result.json": result, "notes.json": "{}",
                     "call.json": #"{"call_type":"project"}"#, ".call-type": "Project\n", ".share-decision": "shared"]
        for (name, contents) in files { try Data(contents.utf8).write(to: dir.appendingPathComponent(name)) }
        let source = try #require(CallSource(CallSearch.entry(CallItem.item(dir))))
        #expect(source.current(root: root, live: nil))
        for (name, contents) in [
            (".private", ""), (".skipped", ""), (".share-decision", "private"), (".call-type", "personal\n"),
            ("call.json", #"{"call_type":"confidential"}"#), ("ask.json", #"{"personal":[{"quote":"example"}]}"#),
            ("meta.json", #"{"meeting_type":"private"}"#), ("meta.json", #"{"meetingType":"personal"}"#),
            ("meta.json", #"{"isPrivate":true}"#), ("meta.json", #"{"privacy":"personal"}"#),
            ("result.json", #"{"filed":true,"call_type":"project","one_line":"Launch","private":true}"#),
            ("result.json", result.replacingOccurrences(of: "shared", with: "private")),
            ("notes.json", "[]"), ("meta.json", "{"), ("call.json", "{}"), ("notes.json", #"{"subjects":"bad"}"#)
        ] {
            let url = dir.appendingPathComponent(name)
            try Data(contents.utf8).write(to: url)
            #expect(!source.current(root: root, live: nil))
            #expect(CallSource(CallSearch.entry(CallItem.item(dir))) == nil)
            if let original = files[name] { try Data(original.utf8).write(to: url) }
            else { try fm.removeItem(at: url) }
        }
        for name in files.keys {
            let url = dir.appendingPathComponent(name)
            let other = root.appendingPathComponent(name)
            try fm.linkItem(at: url, to: other)
            #expect(!source.current(root: root, live: nil))
            try fm.removeItem(at: url)
            try fm.createSymbolicLink(at: url, withDestinationURL: other)
            #expect(!source.current(root: root, live: nil))
            try fm.removeItem(at: url)
            try fm.moveItem(at: other, to: url)
        }
        #expect(source.current(root: root, live: nil))
    }

    @MainActor @Test func onlyExcerptsAndCurrentConversationReachTheModel() async throws {
        let chat = CallConversation()
        chat.select(try #require(CallSource(entry())), include: true)
        let second = try #require(CallSource(entry("second")))
        chat.select(second, include: true)
        chat.presented = true
        chat.draft = "Draft tasks"
        await chat.ask(validate: { _ in true }) { request in
            let text = String(decoding: try JSONEncoder().encode(request), as: UTF8.self)
            #expect(!text.contains("Excluded") && !text.contains("synthetic"))
            #expect(request.calls.map(\.summary) == ["Review first", "Review second"])
            #expect(request.calls.first?.subjects == ["Launch"])
            return "Review the launch"
        }?.value
        chat.draft = "Shorten that"
        await chat.ask(validate: { _ in true }) { request in
            #expect(request.history.first?.answer == "Review the launch")
            #expect(request.question == "Shorten that")
            return "Review launch"
        }?.value
        #expect(chat.turns.count == 2)
        chat.select(second, include: false)
        #expect(chat.sources.count == 1 && chat.turns.isEmpty && chat.draft.isEmpty && !chat.presented)
    }

    @MainActor @Test func changedSelectionClearsDraft() throws {
        let chat = CallConversation()
        var row = entry()
        chat.select(try #require(CallSource(row)), include: true)
        chat.draft = "Draft tasks"
        chat.reconcile([row])
        #expect(!chat.sources.isEmpty)
        row.oneLine = "Changed"
        chat.reconcile([row])
        #expect(chat.sources.isEmpty && chat.draft.isEmpty)
    }

    @MainActor @Test func revokeBeforeOrAfterAnswer() async throws {
        for initiallyValid in [false, true] {
            let chat = CallConversation()
            chat.select(try #require(CallSource(entry())), include: true)
            chat.presented = true
            chat.draft = "Draft a task"
            var called = false
            await chat.ask(validate: { _ in initiallyValid && !called }) { _ in
                called = true
                return "Stale answer"
            }?.value
            #expect(called == initiallyValid)
            #expect(chat.sources.isEmpty && chat.turns.isEmpty && chat.draft.isEmpty && !chat.presented)
        }
    }

    @MainActor @Test func lateAnswerCannotRestoreClosedConversation() async throws {
        let chat = CallConversation()
        chat.select(try #require(CallSource(entry())), include: true)
        chat.presented = true
        chat.draft = "Summarise"
        await chat.ask(validate: { _ in true }) { _ in
            chat.clear()
            return "Stale answer"
        }?.value
        #expect(chat.sources.isEmpty && chat.turns.isEmpty && !chat.busy && !chat.presented)
    }
}
