import Testing
import Foundation
@testable import CallRecorder

/// The live transcription worker runs while a call is recorded and is stopped with it.
@Suite struct LiveTranscriberTests {
    func tempDir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("live-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func startsWithTheCallAndStopsWithIt() async throws {
        let d = try tempDir()
        defer { try? FileManager.default.removeItem(at: d) }
        // A stand-in for the venv's python: records its arguments, then waits to be stopped.
        let py = d.appendingPathComponent("python")
        try "#!/bin/sh\necho \"$@\" > \"$2/args\"\nexec sleep 60\n".write(to: py, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: py.path)
        let script = d.appendingPathComponent("live_transcribe.py")
        try "".write(to: script, atomically: true, encoding: .utf8)
        let live = LiveTranscriber(python: py, script: script)
        live.start(dir: d)
        #expect(live.isRunning)
        let p = try #require(live.process)
        for _ in 0..<50 where !FileManager.default.fileExists(atPath: d.appendingPathComponent("args").path) {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let args = try String(contentsOf: d.appendingPathComponent("args"), encoding: .utf8)
        #expect(args.trimmingCharacters(in: .whitespacesAndNewlines) == "\(script.path) \(d.path)")
        live.stop()
        for _ in 0..<40 where p.isRunning { try await Task.sleep(nanoseconds: 50_000_000) }
        #expect(!p.isRunning)
        #expect(!live.isRunning)
    }

    @Test func missingWorkerIsNotAnError() throws {
        let d = try tempDir()
        defer { try? FileManager.default.removeItem(at: d) }
        let live = LiveTranscriber(python: d.appendingPathComponent("python"), script: d.appendingPathComponent("x.py"))
        live.start(dir: d)
        #expect(live.process == nil)
        live.stop()
    }
}
