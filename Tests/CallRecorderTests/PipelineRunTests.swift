import Testing
import Foundation
@testable import CallRecorder

/// Every pipeline script is started the same way (Pipeline.process / Pipeline.run).
@Suite struct PipelineRunTests {
    /// A shell script in a folder of its own, removed by the caller.
    func script(_ body: String) throws -> (dir: URL, path: String) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pipeline-run-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = dir.appendingPathComponent("t.sh")
        try ("#!/bin/bash\n" + body + "\n").write(to: f, atomically: true, encoding: .utf8)
        return (dir, f.path)
    }

    @Test func startsTheSameWayEverywhere() {
        let p = Pipeline.process("process.sh", ["/tmp/x"])
        #expect(p.executableURL?.path == "/bin/bash")
        #expect(p.arguments?.last == "/tmp/x")
        #expect(p.environment?["PATH"]?.contains("/opt/homebrew/bin") == true)
        #expect(p.environment?["HOME"] == FileManager.default.homeDirectoryForCurrentUser.path)
        #expect(Pipeline.process("refile.py").executableURL?.path == Pipeline.python)
    }

    // A script that writes more to stderr than a pipe holds still ends (both are read at once).
    @Test func readsBothOutputsAtOnce() throws {
        let s = try script("head -c 300000 /dev/zero | tr '\\0' x >&2; echo done; read -r line; echo \"in:$line\"; exit 3")
        defer { try? FileManager.default.removeItem(at: s.dir) }
        let r = try #require(Pipeline.run(script: "t.sh", path: s.path))
        #expect(r.status == 3)
        #expect(r.err.count == 300000)
        // Its input is /dev/null: `read` gets nothing and never waits.
        #expect(r.text == "done\nin:\n")
        #expect(r.lastLine() == "in:")
        #expect(!r.timedOut)
    }

    @Test func mergedErrorsComeInOrder() throws {
        let s = try script("echo one; echo two >&2; echo three")
        defer { try? FileManager.default.removeItem(at: s.dir) }
        let r = try #require(Pipeline.run(script: "t.sh", mergeErrors: true, path: s.path))
        #expect(r.ok)
        #expect(r.text == "one\ntwo\nthree\n")
        #expect(r.err.isEmpty)
    }

    @Test func stopsAScriptThatTakesTooLong() throws {
        let s = try script("exec sleep 30")
        defer { try? FileManager.default.removeItem(at: s.dir) }
        let start = Date()
        let r = try #require(Pipeline.run(script: "t.sh", timeout: 0.5, path: s.path))
        #expect(r.timedOut)
        #expect(r.status == nil)   // stopped by a signal
        #expect(Date().timeIntervalSince(start) < 10)
    }

    @Test func aMissingScriptDoesNotStartOrExitsWithAnError() {
        // bash starts and says the file isn't there: an error exit, never a crash.
        let r = Pipeline.run(script: "t.sh", path: "/nonexistent/t.sh")
        #expect(r?.ok != true)
    }

    // A call folder deleted while it waited is dropped, not retried.
    @Test func aDeletedCallFolderIsGone() throws {
        let s = try script("true")
        #expect(!Processor.gone(s.dir))
        try FileManager.default.removeItem(at: s.dir)
        #expect(Processor.gone(s.dir))
        #expect(PipelineExit(rawValue: 24) == .gone)
    }

    // A recordings folder that isn't there now (an external disk unplugged) makes no call "gone":
    // its calls are looked at again later.
    @Test func aCallInAnUnmountedRecordingsFolderIsNotGone() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("recordings-\(UUID().uuidString)")
        let call = root.appendingPathComponent("2026-12-13 10-05 Weekly team sync", isDirectory: true)
        try FileManager.default.createDirectory(at: call, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(!Processor.gone(call) && !Processor.away(call))
        try FileManager.default.removeItem(at: call)
        #expect(Processor.gone(call) && !Processor.away(call))
        try FileManager.default.removeItem(at: root)
        #expect(!Processor.gone(call) && Processor.away(call))
    }
}
