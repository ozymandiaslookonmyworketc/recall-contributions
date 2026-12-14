import Testing
import Foundation
@testable import CallRecorder

/// Rules the app and the pipeline both hold: each side's copy must say the same. These read the
/// pipeline's own files from the source tree, as test/test_build_prompt.py reads Config.swift.
@Suite struct ParityTests {
    static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func source(_ path: String) throws -> String {
        try String(contentsOf: repo.appendingPathComponent(path), encoding: .utf8)
    }

    /// Every match of `pattern` in `text`, as its capture groups.
    static func groups(_ pattern: String, in text: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            (1..<m.numberOfRanges).map { i in m.range(at: i).location == NSNotFound ? "" : ns.substring(with: m.range(at: i)) }
        }
    }

    // A call's name before the analysis names it: the cases in test/vectors/call_names.json, which
    // test/test_call_name.py runs through util.call_name.
    @Test func callNamesMatchThePipeline() throws {
        let file = Self.repo.appendingPathComponent("test/vectors/call_names.json")
        // Not there (a copy of the app without the pipeline's tests): nothing to compare with.
        guard let data = try? Data(contentsOf: file) else { return }
        let cases = try #require((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["cases"] as? [[String: Any]])
        #expect(!cases.isEmpty)
        for v in cases {
            let title = v["title"] as? String ?? "", app = v["app"] as? String ?? ""
            let people = v["people"] as? [String] ?? [], isEvent = v["isEvent"] as? Bool ?? false
            let name = isEvent ? CallTitle.plain(service: app, title: "", event: title, people: people)
                : CallTitle.plain(service: app, title: title, people: people)
            #expect(name == v["name"] as? String, "\(title) (\(app))")
        }
    }

    // The meeting an address names (a Meet room, a Zoom number): the cases in
    // test/vectors/meeting_keys.json, which test/test_call_name.py runs through build_prompt.call_key.
    @Test func meetingKeysMatchThePipeline() throws {
        let file = Self.repo.appendingPathComponent("test/vectors/meeting_keys.json")
        guard let data = try? Data(contentsOf: file) else { return }
        let cases = try #require((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["cases"] as? [[String: Any]])
        #expect(!cases.isEmpty)
        for v in cases {
            let url = v["url"] as? String ?? ""
            #expect(CallParts.Identity.meeting(url) == v["key"] as? String, "\(url)")
        }
    }

    // The default call types: the pipeline falls back to the same ones (build_prompt.DEFAULT_TYPES).
    @Test func callTypeDefaultsMatchThePipeline() throws {
        let src = try Self.source("pipeline/build_prompt.py")
        let block = try #require(Self.groups(#"DEFAULT_TYPES = \{(.*?)\n\}"#, in: src).first?.first)
        let pairs = Self.groups(#""(\w+)": "([^"]*)""#, in: block)
        #expect(Dictionary(uniqueKeysWithValues: pairs.map { ($0[0], $0[1]) }) == Config().callTypes)
    }

    // How long the Join and brief cards stay, and how early the brief is written: the pipeline's
    // fallbacks for a settings file without them (integrations.py) are the app's defaults.
    @Test func cardDefaultsMatchThePipeline() throws {
        let files = try FileManager.default.contentsOfDirectory(atPath: Self.repo.appendingPathComponent("pipeline").path)
            .filter { $0.hasSuffix(".py") }.sorted()
        let src = try files.map { try Self.source("pipeline/\($0)") }.joined(separator: "\n")
        let c = Config()
        for (key, value) in [("joinPopupSeconds", c.joinPopupSeconds), ("briefSeconds", c.briefSeconds), ("briefAheadMinutes", c.briefAheadMinutes)] {
            // c.get("briefSeconds", 240) or "briefSeconds": 240
            let found = Self.groups("\"\(key)\"\\s*[,:]\\s*(\\d+)", in: src).map { Int($0[0]) }
            #expect(!found.isEmpty, "\(key) not found in pipeline/*.py")
            for n in found { #expect(n == value, "\(key) is \(value) in the app") }
        }
    }

    // A Notion link from result.json is opened only on Notion's own hosts: the same ones as
    // pipeline/notion_ids.py HOSTS, plus a published page's <name>.notion.site.
    @Test func notionHostsMatchThePipeline() throws {
        let src = try Self.source("pipeline/notion_ids.py")
        let tuple = try #require(Self.groups(#"\nHOSTS = \(([^)]*)\)"#, in: src).first?.first)
        let hosts = Set(Self.groups(#""([^"]+)""#, in: tuple).map { $0[0] })
        #expect(hosts == AppController.notionHosts)
    }

    @Test func notionLinksOpenOnlyOnNotionsHosts() {
        for host in ["notion.so", "www.notion.so", "notion.com", "www.notion.com", "app.notion.com", "acme.notion.site", "WWW.Notion.SO"] {
            #expect(AppController.notionURL("https://\(host)/Sync-0123456789abcdef0123456789abcdef") != nil, "\(host)")
        }
        for link in ["http://www.notion.so/x", "https://notion.site/x", "https://app.notion.so/x", "https://example.com/notion.so",
                     "https://notion.so.example.com/x", "https://www.notion.so@example.com/x", "https://a.b.notion.site/x", "https://-a.notion.site/x", "javascript:alert(1)"] {
            #expect(AppController.notionURL(link) == nil, "\(link)")
        }
    }
}
