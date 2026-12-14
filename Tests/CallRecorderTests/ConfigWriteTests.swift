import Testing
import Foundation
@testable import CallRecorder

/// Config.set changes one key and keeps the rest; settings and other private files are written
/// readable only by the owner; app.log is moved aside once it is large.
@Suite struct ConfigWriteTests {
    private func folder() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("callrec-write-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private func mode(_ u: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: u.path))?[.posixPermissions] as? NSNumber)?.intValue ?? -1
    }

    @Test func setKeepsTheOtherSettingsAndTheFilePrivate() throws {
        let d = try folder()
        defer { try? FileManager.default.removeItem(at: d) }
        let file = d.appendingPathComponent("config.json")
        try Data(#"{"ownerName": "Dana Levi", "teammates": ["dana@example.com"]}"#.utf8).write(to: file)
        #expect(Config.set("brief", false, in: file))
        let j = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        #expect(j?["ownerName"] as? String == "Dana Levi")
        #expect(j?["brief"] as? Bool == false)
        #expect(mode(file) == 0o600)
    }

    // There but not readable this time: never replaced with a file holding only the one key.
    @Test func setRefusesAFileItCantRead() throws {
        let d = try folder()
        defer { try? FileManager.default.removeItem(at: d) }
        let file = d.appendingPathComponent("config.json")
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)   // exists, can't be read as a file
        #expect(!Config.set("brief", false, in: file))
        var isDir: ObjCBool = false
        let there = FileManager.default.fileExists(atPath: file.path, isDirectory: &isDir)
        #expect(there && isDir.boolValue)
        // Not JSON: refused too.
        let bad = d.appendingPathComponent("bad.json")
        try Data("{ half".utf8).write(to: bad)
        #expect(!Config.set("brief", false, in: bad))
        #expect(try Data(contentsOf: bad) == Data("{ half".utf8))
        // No file yet: made with the one key.
        let new = d.appendingPathComponent("new.json")
        #expect(Config.set("brief", false, in: new))
        #expect(mode(new) == 0o600)
    }

    @Test func lastGoodCopyIsPrivate() throws {
        let d = try folder()
        defer { try? FileManager.default.removeItem(at: d) }
        let file = d.appendingPathComponent("config.json"), last = d.appendingPathComponent("last.json")
        try Data(#"{"ownerName": "Dana Levi", "shortcuts": {}}"#.utf8).write(to: file)
        try Data("{}".utf8).write(to: last)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: last.path)
        _ = Config.load(from: file, lastGood: last)
        #expect(try Data(contentsOf: last) == Data(contentsOf: file))
        #expect(mode(last) == 0o600)
    }

    @Test func privateFileReplacesWholeAndLeavesNoTemporaryFile() throws {
        let d = try folder()
        defer { try? FileManager.default.removeItem(at: d) }
        let f = d.appendingPathComponent("brief.md")
        try Data("old".utf8).write(to: f)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: f.path)
        #expect(PrivateFile.write(Data("new".utf8), to: f))
        #expect(try Data(contentsOf: f) == Data("new".utf8))
        #expect(mode(f) == 0o600)
        #expect(try FileManager.default.contentsOfDirectory(atPath: d.path) == ["brief.md"])
        #expect(!PrivateFile.write(Data("x".utf8), to: d.appendingPathComponent("missing/brief.md")))
    }

    @Test func largeLogIsMovedAsideKeepingOneOlder() throws {
        let d = try folder()
        defer { try? FileManager.default.removeItem(at: d) }
        let log = d.appendingPathComponent("app.log"), old = d.appendingPathComponent("app.log.1")
        try Data("older".utf8).write(to: old)
        try Data(repeating: 65, count: 20).write(to: log)
        Log.rotate(log, limit: 100)                          // small: left as it is
        #expect(FileManager.default.fileExists(atPath: log.path))
        #expect(try Data(contentsOf: old) == Data("older".utf8))
        Log.rotate(log, limit: 10)
        #expect(!FileManager.default.fileExists(atPath: log.path))
        #expect(try Data(contentsOf: old) == Data(repeating: 65, count: 20))
    }
}
