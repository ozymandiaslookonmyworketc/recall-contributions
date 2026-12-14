import Testing
import Foundation
@testable import CallRecorder

/// A call's AI token count on Home: usage.jsonl (pipeline/usage.py), the old output files, the parts.
@Suite struct CallUsageTests {
    private func folder(_ name: String, in root: URL) -> URL {
        let d = root.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func addsUpTheLinesTheOldSessionsAndTheParts() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let head = folder("2026-01-02_1030_meet", in: root), part = folder("2026-01-02_1050_meet", in: root)
        try Data("""
        {"at": 1, "step": "filing", "input": 100, "output": 20, "cache_read": 1000, "cache_write": 0, "cost": 0.25, "ai": "claude"}
        not json
        {"at": 2, "step": "made-up", "input": 999}

        """.utf8).write(to: head.appendingPathComponent("usage.jsonl"))
        // Analysed before usage.jsonl existed: its output file still counts.
        try Data(#"{"type": "result", "total_cost_usd": 1.5, "usage": {"input_tokens": 10, "output_tokens": 5}}"#.utf8)
            .write(to: head.appendingPathComponent("analysis_output.json"))
        try Data((#"{"at": 3, "step": "summarize", "input": 50, "output": 10, "cost": null, "ai": "openai"}"# + "\n").utf8)
            .write(to: part.appendingPathComponent("usage.jsonl"))
        let meta: [String: Any] = ["parts": [part.lastPathComponent, part.lastPathComponent, head.lastPathComponent, "../x"]]
        let u = try #require(CallUsage.load(head, meta: meta))
        #expect(u.tokens == 1120 + 15 + 60)
        #expect(u.steps.map(\.step) == ["filing", "analysis", "summarize"])
        #expect(u.cost == 1.75 && u.costUnknown)
        #expect(u.label == "1.2k tokens" && !u.help.contains("$"))
    }

    @Test func aBriefWrittenAheadCountsOnce() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let d = folder("call", in: root)
        let ahead: [String: Any] = ["ok": true, "answer": "x", "usage": [["input": 400, "output": 100, "cost": 0.02]]]
        let file = root.appendingPathComponent("ahead.json")
        CallUsage.addBrief(ahead, from: file, to: d)
        CallUsage.addBrief(ahead, from: file, to: d)
        let u = try #require(CallUsage.load(d, meta: [:]))
        #expect(u.tokens == 500 && u.steps.map(\.step) == ["brief"])
        #expect(CallUsage.load(folder("empty", in: root), meta: [:]) == nil)
    }
}
