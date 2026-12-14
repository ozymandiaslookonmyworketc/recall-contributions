import Foundation
import SwiftUI

/// One "What's new" note: a file in whats-new/ named YYYY-MM-DD-short-name.md, a "# Title" line,
/// then a sentence or two (whats-new/README.md).
struct WhatsNewEntry: Identifiable, Equatable {
    /// The file name, which is also how this Mac remembers it was shown.
    let id: String
    let date: Date?
    let title: String
    let body: String
}

/// The notes shown once after an update. install.sh copies whats-new/ next to the pipeline;
/// whats-new-seen lists the notes this Mac has shown (one file name a line).
enum WhatsNew {
    static var folder: URL {
        let u = Config.supportDir.appendingPathComponent("whats-new", isDirectory: true)
        #if DEBUG
        // Run from a checkout (swift run): the repo's own folder.
        if !FileManager.default.fileExists(atPath: u.path) {
            return URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../whats-new").standardized
        }
        #endif
        return u
    }
    static var seenFile: URL { Config.supportDir.appendingPathComponent("whats-new-seen") }

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// A note from its file name and text, or nil when either isn't in the expected shape.
    static func parse(name: String, text: String) -> WhatsNewEntry? {
        guard name.range(of: #"^\d{4}-\d{2}-\d{2}-[a-z0-9][a-z0-9-]*\.md$"#, options: .regularExpression) != nil,
              let date = day.date(from: String(name.prefix(10))) else { return nil }
        var lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        while let f = lines.first, f.isEmpty { lines.removeFirst() }
        guard let first = lines.first, first.hasPrefix("# ") else { return nil }
        let title = String(first.dropFirst(2).trimmingCharacters(in: .whitespaces).prefix(100))
        guard !title.isEmpty else { return nil }
        let body = lines.dropFirst().joined(separator: " ").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return WhatsNewEntry(id: name, date: date, title: title, body: String(body.prefix(600)))
    }

    /// Every note, newest day first (file names start with the date), then by name within a day.
    static func load(from dir: URL = folder) -> [WhatsNewEntry] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.sorted { a, b in a.prefix(10) != b.prefix(10) ? a.prefix(10) > b.prefix(10) : a < b }.compactMap { n in
            guard n.hasSuffix(".md"), n != "README.md", n.count <= 120,
                  let d = try? Data(contentsOf: dir.appendingPathComponent(n)), d.count <= 4096,
                  let t = String(data: d, encoding: .utf8) else { return nil }
            return parse(name: n, text: t)
        }
    }

    /// The notes this Mac has shown; nil when it never kept a list (an install from before notes).
    static func seen(at file: URL = seenFile) -> Set<String>? {
        guard let t = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        return Set(t.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    /// The notes not shown yet. With no list at all every note is new: the first update that
    /// brings notes shows them all (a fresh install marks them seen instead, see AppController).
    static func unseen(_ entries: [WhatsNewEntry], seen: Set<String>?) -> [WhatsNewEntry] {
        guard let seen else { return entries }
        return entries.filter { !seen.contains($0.id) }
    }

    /// A fresh install: this Mac never kept a list of shown notes and never finished a first run.
    /// Its notes all count as shown (there is nothing "new" to someone who just installed). An
    /// install from before notes existed has finished its first run, and gets them as new.
    static func isFresh(seen: Set<String>?, firstRunDone: Bool) -> Bool { seen == nil && !firstRunDone }

    /// Remember these as shown (added to the list; a note removed from the repo stays listed, harmlessly).
    static func markSeen(_ ids: [String], at file: URL = seenFile) {
        let all = (seen(at: file) ?? []).union(ids)
        try? (all.sorted().joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    /// For a notification: "Suggested call types" or "Suggested call types, and 2 more".
    static func summary(_ fresh: [WhatsNewEntry]) -> String {
        guard let first = fresh.first else { return "" }
        return fresh.count == 1 ? first.title : "\(first.title), and \(fresh.count - 1) more"
    }
}

/// The window's "What's new" sheet (over Home): every note, newest first, by day; the ones new since the last
/// update are marked New.
struct WhatsNewView: View {
    @ObservedObject var model: MainModel

    private static let dayTitle: DateFormatter = {
        let f = DateFormatter(); f.timeZone = TimeZone(identifier: "UTC"); f.setLocalizedDateFormatFromTemplate("EEEEdMMMMyyyy"); return f
    }()

    private var days: [(String, [WhatsNewEntry])] {
        var out: [(String, [WhatsNewEntry])] = []
        for e in model.notes {
            let d = e.date.map { Self.dayTitle.string(from: $0) } ?? ""
            if out.last?.0 == d { out[out.count - 1].1.append(e) } else { out.append((d, [e])) }
        }
        return out
    }

    private func text(_ s: String) -> Text {
        if let a = try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) { return Text(a) }
        return Text(s)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("What's new").font(.title2.bold())
            if model.notes.isEmpty {
                Card { Text("Nothing here yet. After an update, what changed shows up here.").foregroundStyle(.secondary) }
            }
            ForEach(days, id: \.0) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group.0).font(.headline).foregroundStyle(.secondary)
                    ForEach(group.1) { e in
                        Card(tint: model.highlightedNotes.contains(e.id) ? .accentColor : nil) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                text(e.title).font(.body.weight(.semibold))
                                if model.highlightedNotes.contains(e.id) {
                                    Text("New").font(.caption.weight(.semibold)).foregroundStyle(.white)
                                        .padding(.horizontal, 6).padding(.vertical, 1)
                                        .background(Capsule().fill(Color.accentColor))
                                }
                            }
                            if !e.body.isEmpty {
                                text(e.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }
}
