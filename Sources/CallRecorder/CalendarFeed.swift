import Foundation

/// A calendar read from its secret iCal address (Google: "Secret address in iCal format"; Outlook:
/// a published calendar's ICS link), for the Join card when the calendar isn't in macOS Calendar.
/// Only what the card needs: each meeting's start, title and the text its link may be in, with
/// repeating meetings worked out for the next day. Rules this doesn't know are skipped (no card),
/// never guessed.
enum ICS {
    struct Occurrence: Equatable {
        let uid: String
        let title: String
        let start: Date
        /// Where a meeting link may be: conference properties, URL, location, description.
        let texts: [String]
        /// The calendar's owner declined it (Google marks them on the owner's own attendee line).
        var declined = false
        /// The owner was invited and hasn't answered (and isn't the organiser). False when the
        /// owner's own line can't be told (no owner address, or not on the invite).
        var unanswered = false
    }

    /// The meetings in `text` that start between `from` and `to`.
    static func occurrences(_ text: String, from: Date, to: Date, local: TimeZone = .current) -> [Occurrence] {
        let lines = unfold(text)
        // Google names a person's calendar by their address: that attendee is the owner.
        let owner = lines.first { $0.uppercased().hasPrefix("X-WR-CALNAME:") }
            .map { String($0.dropFirst("X-WR-CALNAME:".count)).trimmingCharacters(in: .whitespaces).lowercased() }
            .flatMap { $0.contains("@") && !$0.contains(" ") ? $0 : nil }
        var zones: [String: Zone] = [:]
        var events: [Event] = []
        var i = 0
        while i < lines.count {
            let line = lines[i]
            if line == "BEGIN:VTIMEZONE" {
                var block: [String] = []
                i += 1
                while i < lines.count, lines[i] != "END:VTIMEZONE" { block.append(lines[i]); i += 1 }
                if let (id, z) = vtimezone(block) { zones[id] = z }
            } else if line == "BEGIN:VEVENT" {
                var block: [Prop] = []
                var depth = 0
                i += 1
                while i < lines.count {
                    let l = lines[i]
                    if l.hasPrefix("BEGIN:") { depth += 1 }      // a VALARM inside: its properties aren't the event's
                    else if l.hasPrefix("END:") { if depth == 0 { break }; depth -= 1 }
                    else if depth == 0, let p = Prop(l) { block.append(p) }
                    i += 1
                }
                events.append(Event(block, owner: owner))
            }
            i += 1
        }

        func zone(_ p: Prop) -> Zone {
            if p.value.hasSuffix("Z") { return .tz(TimeZone(identifier: "UTC")!) }
            guard let id = p.params["TZID"] else { return .tz(local) }
            if let z = zones[id], case .rules = z {
                // A VTIMEZONE block: an IANA name of the same name is still the better rule.
                if let tz = TimeZone(identifier: id) { return .tz(tz) }
                if let w = windowsZones[id], let tz = TimeZone(identifier: w) { return .tz(tz) }
                return z
            }
            if let tz = TimeZone(identifier: id) ?? windowsZones[id].flatMap(TimeZone.init(identifier:)) { return .tz(tz) }
            return zones[id] ?? .tz(local)
        }

        var out: [Occurrence] = []
        var moved: Set<String> = []   // uid + original start of occurrences that an override replaces
        for e in events where e.recurrenceID != nil {
            if let r = e.recurrenceID, let d = instant(r, zone(r)) { moved.insert("\(e.uid)|\(Int(d.timeIntervalSince1970))") }
        }
        for e in events {
            guard let sp = e.start, !e.allDay, let first = LocalTime(sp.value) else { continue }
            let z = zone(sp)
            var excluded = Set<Int>()
            for p in e.exdates {
                for v in p.value.split(separator: ",") {
                    let one = Prop(name: p.name, params: p.params, value: String(v))
                    if let d = instant(one, zone(one)) { excluded.insert(Int(d.timeIntervalSince1970)) }
                }
            }
            var starts: [Date] = []
            if e.recurrenceID == nil, let rr = e.rrule {
                guard let rule = RRule(rr) else { continue }
                starts = rule.starts(first: first, zone: z, from: from, to: to)
            } else if let d = first.date(in: z) {
                starts = [d]
            }
            for s in starts where s >= from && s <= to && !e.cancelled {
                let key = Int(s.timeIntervalSince1970)
                if excluded.contains(key) { continue }
                if e.recurrenceID == nil, moved.contains("\(e.uid)|\(key)") { continue }
                out.append(Occurrence(uid: e.uid, title: e.summary, start: s, texts: e.texts, declined: e.declined,
                                      unanswered: e.unanswered))
            }
        }
        return out.sorted { $0.start < $1.start }
    }

    private static func instant(_ p: Prop, _ z: Zone) -> Date? { LocalTime(p.value)?.date(in: z) }

    // MARK: lines and properties

    /// A feed's bytes as text, with the folding undone on the bytes first: a fold may fall inside
    /// a character of several bytes (a non-Latin title), and the pieces wouldn't read as UTF-8.
    static func text(_ data: Data) -> String? {
        let d = unfoldBytes(data)
        return String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1)
    }

    /// The bytes without their folds: a line break (CRLF, LF or CR) and the space or tab after it.
    static func unfoldBytes(_ data: Data) -> Data {
        let b = [UInt8](data)
        var out: [UInt8] = []
        out.reserveCapacity(b.count)
        var i = 0
        while i < b.count {
            var j = i
            if b[j] == 0x0D {
                j += 1
                if j < b.count, b[j] == 0x0A { j += 1 }
            } else if b[j] == 0x0A {
                j += 1
            }
            if j > i, j < b.count, b[j] == 0x20 || b[j] == 0x09 { i = j + 1; continue }
            out.append(b[i])
            i += 1
        }
        return Data(out)
    }

    /// Lines with the folding undone (a line starting with a space or tab continues the one before).
    static func unfold(_ text: String) -> [String] {
        var out: [String] = []
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            if let f = raw.first, f == " " || f == "\t", !out.isEmpty { out[out.count - 1] += raw.dropFirst() }
            else if !raw.isEmpty { out.append(String(raw)) }
        }
        return out
    }

    struct Prop {
        let name: String
        let params: [String: String]
        let value: String

        init(name: String, params: [String: String], value: String) { self.name = name; self.params = params; self.value = value }

        /// NAME;PARAM=a;PARAM="b:c":value
        init?(_ line: String) {
            var quoted = false
            var colon: String.Index?
            for i in line.indices {
                if line[i] == "\"" { quoted.toggle() } else if line[i] == ":" && !quoted { colon = i; break }
            }
            guard let colon else { return nil }
            var head: [String] = []
            var cur = ""
            quoted = false
            for ch in line[..<colon] {
                if ch == "\"" { quoted.toggle(); continue }
                if ch == ";" && !quoted { head.append(cur); cur = "" } else { cur.append(ch) }
            }
            head.append(cur)
            name = head[0].uppercased()
            var ps: [String: String] = [:]
            for h in head.dropFirst() {
                let kv = h.split(separator: "=", maxSplits: 1)
                if kv.count == 2 { ps[kv[0].uppercased()] = String(kv[1]) }
            }
            params = ps
            value = String(line[line.index(after: colon)...])
        }

        /// TEXT values: \n is a new line, \, \; \\ are the characters.
        var text: String {
            var out = ""
            var esc = false
            for ch in value {
                if esc {
                    out.append(ch == "n" || ch == "N" ? "\n" : ch)
                    esc = false
                } else if ch == "\\" { esc = true } else { out.append(ch) }
            }
            return out
        }
    }

    private struct Event {
        var uid = ""
        var summary = ""
        var start: Prop?
        var allDay = false
        var rrule: String?
        var exdates: [Prop] = []
        var recurrenceID: Prop?
        var cancelled = false
        var declined = false
        var unanswered = false
        var texts: [String] = []

        init(_ props: [Prop], owner: String?) {
            var conference: [String] = [], other: [String] = []
            var needsAction = false, organiser = false
            for p in props {
                switch p.name {
                case "UID": uid = p.value
                case "SUMMARY": summary = p.text
                case "DTSTART": start = p; allDay = p.params["VALUE"]?.uppercased() == "DATE" || p.value.count == 8
                case "RRULE": rrule = p.value
                case "EXDATE": exdates.append(p)
                case "RECURRENCE-ID": recurrenceID = p
                case "STATUS": cancelled = p.value.uppercased() == "CANCELLED"
                case "X-GOOGLE-CONFERENCE", "X-MICROSOFT-SKYPETEAMSMEETINGURL", "X-MICROSOFT-ONLINEMEETINGEXTERNALLINK",
                     "X-MICROSOFT-ONLINEMEETINGCONFLINK":
                    conference.append(p.text)
                case "URL", "LOCATION", "DESCRIPTION": other.append(p.text)
                case "ORGANIZER":
                    if let owner, p.value.lowercased() == "mailto:" + owner { organiser = true }
                case "ATTENDEE":
                    // Only the owner's own line says what the owner answered.
                    if let owner, p.value.lowercased() == "mailto:" + owner {
                        switch p.params["PARTSTAT"]?.uppercased() {
                        case "DECLINED": declined = true
                        case "NEEDS-ACTION": needsAction = true
                        default: break
                        }
                    }
                default: break
                }
            }
            unanswered = needsAction && !organiser
            texts = conference + other
        }
    }

    // MARK: times

    /// A date and time as written (no zone yet).
    struct LocalTime: Equatable {
        var y, mo, d, h, mi, s: Int

        /// "20261208T130000Z", "20261208T130000" or "20261208".
        init?(_ v: String) {
            let c = Array(v.trimmingCharacters(in: .whitespaces).uppercased())
            // Digits only (Int("-1") is a number too).
            func num(_ a: Int, _ n: Int) -> Int? {
                guard a + n <= c.count, c[a..<a + n].allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
                return Int(String(c[a..<a + n]))
            }
            guard c.count >= 8, let y = num(0, 4), let mo = num(4, 2), let d = num(6, 2), (1...12).contains(mo), (1...31).contains(d) else { return nil }
            self.y = y; self.mo = mo; self.d = d; h = 0; mi = 0; s = 0
            if c.count >= 15, c[8] == "T" {
                guard let h = num(9, 2), let mi = num(11, 2), let s = num(13, 2) else { return nil }
                self.h = h; self.mi = mi; self.s = s
            }
        }

        init(y: Int, mo: Int, d: Int, h: Int, mi: Int, s: Int) { self.y = y; self.mo = mo; self.d = d; self.h = h; self.mi = mi; self.s = s }

        func date(in z: Zone) -> Date? {
            switch z {
            case .tz(let tz):
                var cal = Calendar(identifier: .gregorian); cal.timeZone = tz
                return cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))
            case .rules(let r):
                let utcSeconds = Double(Day(y, mo, d).n) * 86400 + Double(h * 3600 + mi * 60 + s)
                return Date(timeIntervalSince1970: utcSeconds - Double(r.offset(at: self)))
            }
        }
    }

    /// A day as a count from 1970-01-01, for differences and weekdays without any time zone.
    struct Day: Comparable {
        let n: Int
        init(n: Int) { self.n = n }
        init(_ y: Int, _ m: Int, _ d: Int) {
            // Kept in range, so numbers from a feed can never overflow the sums below.
            let y = max(-99_999, min(99_999, y)), m = max(1, min(12, m)), d = max(1, min(31, d))
            // days_from_civil (Howard Hinnant)
            let yy = m <= 2 ? y - 1 : y
            let era = (yy >= 0 ? yy : yy - 399) / 400
            let yoe = yy - era * 400
            let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
            let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
            n = era * 146097 + doe - 719468
        }
        var ymd: (Int, Int, Int) {
            let z = n + 719468
            let era = (z >= 0 ? z : z - 146096) / 146097
            let doe = z - era * 146097
            let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
            let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
            let mp = (5 * doy + 2) / 153
            let d = doy - (153 * mp + 2) / 5 + 1
            let m = mp < 10 ? mp + 3 : mp - 9
            return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
        }
        /// 0 = Sunday … 6 = Saturday.
        var weekday: Int { ((n % 7) + 11) % 7 }
        static func < (a: Day, b: Day) -> Bool { a.n < b.n }
        static func daysIn(_ y: Int, _ m: Int) -> Int {
            let y = max(-99_999, min(99_999, y)), m = max(1, min(12, m))
            let next = m == 12 ? Day(y + 1, 1, 1) : Day(y, m + 1, 1)
            return next.n - Day(y, m, 1).n
        }
    }

    enum Zone {
        case tz(TimeZone)
        case rules(VZone)
    }

    /// A VTIMEZONE written out as rules (Outlook's "Customized Time Zone"): standard and daylight
    /// offsets with the yearly day each starts.
    struct VZone {
        struct Part { let offset: Int; let start: LocalTime; let month: Int?; let ordinal: Int?; let weekday: Int?; var lastYear: Int? = nil }
        let parts: [Part]

        /// Seconds east of UTC in effect at this local time.
        func offset(at t: LocalTime) -> Int {
            var best: (Int, Int)?   // (when, offset)
            for p in parts {
                for y in [t.y - 1, t.y] {
                    guard let w = when(p, year: y) else { continue }
                    let at = w.n * 86400 + p.start.h * 3600 + p.start.mi * 60
                    let now = Day(t.y, t.mo, t.d).n * 86400 + t.h * 3600 + t.mi * 60
                    if at <= now, best == nil || at > best!.0 { best = (at, p.offset) }
                }
            }
            return best?.1 ?? parts.first?.offset ?? 0
        }

        private func when(_ p: Part, year: Int) -> Day? {
            guard let m = p.month, let o = p.ordinal, let wd = p.weekday else {
                return year == p.start.y ? Day(p.start.y, p.start.mo, p.start.d) : (year > p.start.y ? Day(year, p.start.mo, min(p.start.d, Day.daysIn(year, p.start.mo))) : nil)
            }
            guard year >= p.start.y, year <= (p.lastYear ?? Int.max) else { return nil }
            return RRule.nth(o, wd, year, m)
        }
    }

    private static func vtimezone(_ lines: [String]) -> (String, Zone)? {
        var id: String?
        var parts: [VZone.Part] = []
        var cur: [Prop] = []
        var inPart = false
        for l in lines {
            if l == "BEGIN:STANDARD" || l == "BEGIN:DAYLIGHT" { inPart = true; cur = []; continue }
            if l == "END:STANDARD" || l == "END:DAYLIGHT" {
                inPart = false
                guard let off = cur.first(where: { $0.name == "TZOFFSETTO" }).flatMap({ offsetSeconds($0.value) }),
                      let st = cur.first(where: { $0.name == "DTSTART" }).flatMap({ LocalTime($0.value) }) else { continue }
                var month: Int?, ord: Int?, wd: Int?, last: Int?
                if let rr = cur.first(where: { $0.name == "RRULE" }).flatMap({ RRule($0.value) }), rr.freq == "YEARLY",
                   let m = rr.byMonth.first, let bd = rr.byDay.first {
                    month = m; ord = bd.ordinal ?? 1; wd = bd.weekday; last = rr.until?.y   // an old rule (UNTIL 2006) stops
                }
                parts.append(.init(offset: off, start: st, month: month, ordinal: ord, weekday: wd, lastYear: last))
                continue
            }
            if let p = Prop(l) {
                if inPart { cur.append(p) } else if p.name == "TZID" { id = p.value }
            }
        }
        guard let id, !parts.isEmpty else { return nil }
        return (id, .rules(VZone(parts: parts)))
    }

    /// "+0100" → 3600, "-0530" → -19800.
    static func offsetSeconds(_ s: String) -> Int? {
        let c = Array(s.trimmingCharacters(in: .whitespaces))
        guard c.count >= 5, c[0] == "+" || c[0] == "-", let h = Int(String(c[1...2])), let m = Int(String(c[3...4])) else { return nil }
        return (c[0] == "-" ? -1 : 1) * (h * 3600 + m * 60)
    }

    // MARK: repeating meetings

    struct RRule {
        struct ByDay: Equatable { let ordinal: Int?; let weekday: Int }
        let freq: String
        let interval: Int
        let count: Int?
        let until: LocalTime?
        let untilUTC: Bool
        /// UNTIL written as a date only: that whole day counts.
        let untilDateOnly: Bool
        let byDay: [ByDay]
        let byMonthDay: [Int]
        let byMonth: [Int]
        let weekStart: Int

        static let days = ["SU": 0, "MO": 1, "TU": 2, "WE": 3, "TH": 4, "FR": 5, "SA": 6]

        /// nil for a rule this doesn't follow (BYSETPOS, hourly…): such a meeting gets no card.
        init?(_ s: String) {
            var f: String?
            var interval = 1, count: Int?, until: LocalTime?, untilUTC = false, untilDateOnly = false
            var byDay: [ByDay] = [], byMonthDay: [Int] = [], byMonth: [Int] = [], weekStart = 1
            for part in s.split(separator: ";") {
                let kv = part.split(separator: "=", maxSplits: 1).map { String($0).uppercased() }
                guard kv.count == 2 else { continue }
                let (k, v) = (kv[0], kv[1])
                let list = v.split(separator: ",").map(String.init)
                switch k {
                case "FREQ": f = v
                // Numbers out of any calendar's range make the rule one this doesn't follow
                // (and could overflow the sums below): no card, never a crash.
                case "INTERVAL": guard let n = Int(v), (1...1000).contains(n) else { return nil }; interval = n
                case "COUNT": guard let n = Int(v), n > 0 else { return nil }; count = min(n, 10_000)
                case "UNTIL":
                    guard let u = LocalTime(v) else { return nil }
                    until = u; untilUTC = v.hasSuffix("Z"); untilDateOnly = !v.contains("T")
                case "WKST": weekStart = Self.days[v] ?? 1
                case "BYMONTH":
                    byMonth = list.compactMap { Int($0) }.filter { (1...12).contains($0) }
                    guard byMonth.count == list.count else { return nil }
                case "BYMONTHDAY":
                    byMonthDay = list.compactMap { Int($0) }.filter { $0 != 0 && (-31...31).contains($0) }
                    guard byMonthDay.count == list.count else { return nil }
                case "BYDAY":
                    for d in list {
                        guard d.count >= 2, let wd = Self.days[String(d.suffix(2))] else { return nil }
                        let o = d.dropLast(2)
                        if o.isEmpty { byDay.append(.init(ordinal: nil, weekday: wd)) }
                        else if let n = Int(o), n != 0, (-5...5).contains(n) { byDay.append(.init(ordinal: n, weekday: wd)) }
                        else { return nil }
                    }
                default: return nil   // BYSETPOS, BYYEARDAY, BYWEEKNO, BYHOUR…
                }
            }
            guard let f, ["DAILY", "WEEKLY", "MONTHLY", "YEARLY"].contains(f) else { return nil }
            // An ordinal weekday is only followed within a month.
            if byDay.contains(where: { $0.ordinal != nil }) && !(f == "MONTHLY" || (f == "YEARLY" && !byMonth.isEmpty)) { return nil }
            freq = f
            self.interval = interval; self.count = count; self.until = until; self.untilUTC = untilUTC
            self.untilDateOnly = untilDateOnly; self.byDay = byDay; self.byMonthDay = byMonthDay; self.byMonth = byMonth
            self.weekStart = weekStart
        }

        /// The day of the month of the `o`th (negative: from the end) weekday `wd`.
        static func nth(_ o: Int, _ wd: Int, _ y: Int, _ m: Int) -> Day? {
            let len = Day.daysIn(y, m)
            if o > 0 {
                let first = Day(y, m, 1)
                let d = 1 + (wd - first.weekday + 7) % 7 + (o - 1) * 7
                return d <= len ? Day(y, m, d) : nil
            }
            let last = Day(y, m, len)
            let d = len - (last.weekday - wd + 7) % 7 + (o + 1) * 7
            return d >= 1 ? Day(y, m, d) : nil
        }

        private func inMonth(_ day: Day, _ y: Int, _ m: Int, _ first: Day) -> Bool {
            let (_, _, d) = day.ymd
            let len = Day.daysIn(y, m)
            if !byMonthDay.isEmpty, !byMonthDay.contains(where: { ($0 > 0 ? $0 : len + 1 + $0) == d }) { return false }
            if !byDay.isEmpty {
                return byDay.contains { b in
                    if let o = b.ordinal { return Self.nth(o, b.weekday, y, m) == day }
                    return b.weekday == day.weekday
                }
            }
            if byMonthDay.isEmpty { return d == first.ymd.2 }
            return true
        }

        func matches(_ day: Day, first: Day) -> Bool {
            guard day >= first else { return false }
            let (y, m, _) = day.ymd
            let (fy, fm, _) = first.ymd
            if !byMonth.isEmpty && !byMonth.contains(m) { return false }
            switch freq {
            case "DAILY":
                if (day.n - first.n) % interval != 0 { return false }
                if !byDay.isEmpty && !byDay.contains(where: { $0.weekday == day.weekday }) { return false }
                if !byMonthDay.isEmpty { return inMonth(day, y, m, first) }
                return true
            case "WEEKLY":
                let ws = { (d: Day) in d.n - (d.weekday - weekStart + 7) % 7 }
                if ((ws(day) - ws(first)) / 7) % interval != 0 { return false }
                let wds = byDay.isEmpty ? [first.weekday] : byDay.map(\.weekday)
                return wds.contains(day.weekday)
            case "MONTHLY":
                if ((y * 12 + m) - (fy * 12 + fm)) % interval != 0 { return false }
                return inMonth(day, y, m, first)
            case "YEARLY":
                if (y - fy) % interval != 0 { return false }
                // BYDAY or BYMONTHDAY with no BYMONTH: every month of the year.
                if byMonth.isEmpty && byDay.isEmpty && byMonthDay.isEmpty && m != fm { return false }
                return inMonth(day, y, m, first)
            default:
                return false
            }
        }

        /// Starts between `from` and `to`, counting from the first (COUNT, UNTIL).
        func starts(first: LocalTime, zone: Zone, from: Date, to: Date) -> [Date] {
            let firstDay = Day(first.y, first.mo, first.d)
            // Local day bounds, with a day either side for zones.
            let utc = TimeZone(identifier: "UTC")!
            var cal = Calendar(identifier: .gregorian); cal.timeZone = utc
            let f = cal.dateComponents([.year, .month, .day], from: from), t = cal.dateComponents([.year, .month, .day], from: to)
            let lo = Day(f.year!, f.month!, f.day!).n - 1, hi = Day(t.year!, t.month!, t.day!).n + 1
            guard hi >= firstDay.n else { return [] }
            // COUNT needs every occurrence from the first; otherwise start near the window.
            var n = count == nil ? max(firstDay.n, lo) : firstDay.n
            var seen = 0
            var out: [Date] = []
            var steps = 0
            while n <= hi, steps < 50_000 {
                steps += 1
                let day = Day(n: n)
                defer { n += 1 }
                // The first meeting (DTSTART) always counts, even on a day the rule wouldn't pick.
                guard n == firstDay.n || matches(day, first: firstDay) else { continue }
                seen += 1
                if let c = count, seen > c { break }
                let (y, m, d) = day.ymd
                let lt = LocalTime(y: y, mo: m, d: d, h: first.h, mi: first.mi, s: first.s)
                guard let at = lt.date(in: zone) else { continue }
                if let u = until {
                    let limit = untilUTC ? u.date(in: .tz(utc))
                        : untilDateOnly ? LocalTime(y: u.y, mo: u.mo, d: u.d, h: 23, mi: 59, s: 59).date(in: zone)
                        : u.date(in: zone)
                    if let limit, at > limit { break }
                }
                if n >= lo { out.append(at) }
            }
            return out
        }
    }

    /// Outlook writes Windows zone names. The common ones, by their IANA name (CLDR's windowsZones).
    static let windowsZones: [String: String] = [
        "Dateline Standard Time": "Etc/GMT+12", "UTC-11": "Etc/GMT+11", "Hawaiian Standard Time": "Pacific/Honolulu",
        "Alaskan Standard Time": "America/Anchorage", "Pacific Standard Time (Mexico)": "America/Tijuana",
        "Pacific Standard Time": "America/Los_Angeles", "US Mountain Standard Time": "America/Phoenix",
        "Mountain Standard Time (Mexico)": "America/Mazatlan", "Mountain Standard Time": "America/Denver",
        "Central America Standard Time": "America/Guatemala", "Central Standard Time": "America/Chicago",
        "Central Standard Time (Mexico)": "America/Mexico_City", "Canada Central Standard Time": "America/Regina",
        "SA Pacific Standard Time": "America/Bogota", "Eastern Standard Time": "America/New_York",
        "Eastern Standard Time (Mexico)": "America/Cancun", "US Eastern Standard Time": "America/Indiana/Indianapolis",
        "Venezuela Standard Time": "America/Caracas", "Atlantic Standard Time": "America/Halifax",
        "SA Western Standard Time": "America/La_Paz", "Pacific SA Standard Time": "America/Santiago",
        "Newfoundland Standard Time": "America/St_Johns", "E. South America Standard Time": "America/Sao_Paulo",
        "Argentina Standard Time": "America/Argentina/Buenos_Aires", "SA Eastern Standard Time": "America/Cayenne",
        "Montevideo Standard Time": "America/Montevideo", "UTC-02": "Etc/GMT+2", "Azores Standard Time": "Atlantic/Azores",
        "Cape Verde Standard Time": "Atlantic/Cape_Verde", "UTC": "Etc/UTC", "Coordinated Universal Time": "Etc/UTC",
        "GMT Standard Time": "Europe/London", "Greenwich Standard Time": "Atlantic/Reykjavik",
        "Morocco Standard Time": "Africa/Casablanca", "W. Europe Standard Time": "Europe/Berlin",
        "Central Europe Standard Time": "Europe/Budapest", "Romance Standard Time": "Europe/Paris",
        "Central European Standard Time": "Europe/Warsaw", "W. Central Africa Standard Time": "Africa/Lagos",
        "GTB Standard Time": "Europe/Bucharest", "Middle East Standard Time": "Asia/Beirut", "Egypt Standard Time": "Africa/Cairo",
        "E. Europe Standard Time": "Europe/Chisinau", "South Africa Standard Time": "Africa/Johannesburg",
        "FLE Standard Time": "Europe/Kiev", "Israel Standard Time": "Asia/Jerusalem", "Jordan Standard Time": "Asia/Amman",
        "Turkey Standard Time": "Europe/Istanbul", "Arabic Standard Time": "Asia/Baghdad", "Arab Standard Time": "Asia/Riyadh",
        "Russian Standard Time": "Europe/Moscow", "E. Africa Standard Time": "Africa/Nairobi", "Iran Standard Time": "Asia/Tehran",
        "Arabian Standard Time": "Asia/Dubai", "Azerbaijan Standard Time": "Asia/Baku", "Georgian Standard Time": "Asia/Tbilisi",
        "Caucasus Standard Time": "Asia/Yerevan", "Afghanistan Standard Time": "Asia/Kabul", "West Asia Standard Time": "Asia/Tashkent",
        "Pakistan Standard Time": "Asia/Karachi", "India Standard Time": "Asia/Kolkata", "Sri Lanka Standard Time": "Asia/Colombo",
        "Nepal Standard Time": "Asia/Kathmandu", "Central Asia Standard Time": "Asia/Almaty", "Bangladesh Standard Time": "Asia/Dhaka",
        "Myanmar Standard Time": "Asia/Yangon", "SE Asia Standard Time": "Asia/Bangkok", "China Standard Time": "Asia/Shanghai",
        "Singapore Standard Time": "Asia/Singapore", "W. Australia Standard Time": "Australia/Perth", "Taipei Standard Time": "Asia/Taipei",
        "Tokyo Standard Time": "Asia/Tokyo", "Korea Standard Time": "Asia/Seoul", "Cen. Australia Standard Time": "Australia/Adelaide",
        "AUS Central Standard Time": "Australia/Darwin", "E. Australia Standard Time": "Australia/Brisbane",
        "AUS Eastern Standard Time": "Australia/Sydney", "Tasmania Standard Time": "Australia/Hobart",
        "New Zealand Standard Time": "Pacific/Auckland", "Fiji Standard Time": "Pacific/Fiji", "Tonga Standard Time": "Pacific/Tongatapu",
    ]
}

/// A pasted calendar link, as it may be shown (the link itself is a secret: it reads the whole calendar).
enum CalendarLink {
    /// webcal:// is https://; anything but https is refused.
    static func url(_ s: String) -> URL? {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.lowercased().hasPrefix("webcal://") { t = "https://" + t.dropFirst("webcal://".count) }
        guard let u = URL(string: t), u.scheme?.lowercased() == "https", let h = u.host, !h.isEmpty, u.user == nil, u.password == nil, u.port == nil else { return nil }
        return u
    }

    /// "calendar.google.com · 3f2a": the host and a short fingerprint, never the secret part.
    static func label(_ s: String) -> String {
        var h: UInt32 = 2166136261
        for b in s.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
        return "\(url(s)?.host ?? "link") · \(String(format: "%08x", h))"
    }
}
