import Testing
import Foundation
@testable import CallRecorder

/// Calendar links (secret iCal addresses): the meetings, repeating ones and time zones worked out
/// the way Google Calendar and Outlook write them.
@Suite struct CalendarFeedTests {
    private func at(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }
    private func cal(_ body: String) -> String {
        "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Test//EN\r\n" + body + "END:VCALENDAR\r\n"
    }

    @Test func readsAGoogleStyleEvent() {
        let text = cal("""
        BEGIN:VEVENT\r
        DTSTART;TZID=Europe/Budapest:20261208T140000\r
        DTEND;TZID=Europe/Budapest:20261208T143000\r
        UID:one@google.com\r
        SUMMARY:Weekly sync\\, product\r
        DESCRIPTION:Join with Google Meet: https://meet.google.com/abc-d\r
         efg-hij\\nOr dial: +1 555 0100\r
        BEGIN:VALARM\r
        DESCRIPTION:This is an event reminder\r
        END:VALARM\r
        END:VEVENT\r

        """)
        let occ = ICS.occurrences(text, from: at("2026-12-08T00:00:00Z"), to: at("2026-12-09T00:00:00Z"))
        #expect(occ.count == 1)
        #expect(occ.first?.start == at("2026-12-08T13:00:00Z"))
        #expect(occ.first?.title == "Weekly sync, product")
        #expect(MeetingLink.find(in: occ.first?.texts ?? [])?.url.absoluteString == "https://meet.google.com/abc-defg-hij")
    }

    @Test func weeklyWithAnExceptionAndAMovedOne() {
        let text = cal("""
        BEGIN:VEVENT\r
        DTSTART;TZID=Europe/Budapest:20261130T100000\r
        RRULE:FREQ=WEEKLY;BYDAY=MO,WE;UNTIL=20261231T000000Z\r
        EXDATE;TZID=Europe/Budapest:20261209T100000\r
        UID:standup\r
        SUMMARY:Standup\r
        LOCATION:https://zoom.us/j/123456789\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        DTSTART;TZID=Europe/Budapest:20261214T120000\r
        RECURRENCE-ID;TZID=Europe/Budapest:20261214T100000\r
        UID:standup\r
        SUMMARY:Standup (moved)\r
        LOCATION:https://zoom.us/j/123456789\r
        END:VEVENT\r

        """)
        let occ = ICS.occurrences(text, from: at("2026-12-07T00:00:00Z"), to: at("2026-12-15T23:00:00Z"))
        #expect(occ.map(\.start) == [at("2026-12-07T09:00:00Z"), at("2026-12-14T11:00:00Z")])
        #expect(occ.last?.title == "Standup (moved)")
        // After UNTIL: nothing.
        #expect(ICS.occurrences(text, from: at("2027-01-01T00:00:00Z"), to: at("2027-01-10T00:00:00Z")).isEmpty)
    }

    @Test func outlookWindowsZoneAndTeamsLink() {
        let text = cal("""
        BEGIN:VTIMEZONE\r
        TZID:W. Europe Standard Time\r
        BEGIN:STANDARD\r
        DTSTART:16010101T030000\r
        TZOFFSETFROM:+0200\r
        TZOFFSETTO:+0100\r
        RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=-1SU;BYMONTH=10\r
        END:STANDARD\r
        BEGIN:DAYLIGHT\r
        DTSTART:16010101T020000\r
        TZOFFSETFROM:+0100\r
        TZOFFSETTO:+0200\r
        RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=-1SU;BYMONTH=3\r
        END:DAYLIGHT\r
        END:VTIMEZONE\r
        BEGIN:VEVENT\r
        DTSTART;TZID=W. Europe Standard Time:20270705T100000\r
        UID:teams-1\r
        SUMMARY:Customer call\r
        DESCRIPTION:Microsoft Teams meeting\\nJoin: <https://teams.microsoft.com/l/meetup-join/19%3ameeting_x%40thread.v2/0?context=%7b%7d>\r
        END:VEVENT\r

        """)
        let occ = ICS.occurrences(text, from: at("2027-07-05T00:00:00Z"), to: at("2027-07-06T00:00:00Z"))
        #expect(occ.first?.start == at("2027-07-05T08:00:00Z"))
        #expect(MeetingLink.find(in: occ.first?.texts ?? [])?.service == "Teams")
    }

    @Test func customZoneFromItsRules() {
        let zone = """
        BEGIN:VTIMEZONE\r
        TZID:Customized Time Zone\r
        BEGIN:STANDARD\r
        DTSTART:16010101T030000\r
        TZOFFSETFROM:+0200\r
        TZOFFSETTO:+0100\r
        RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=-1SU;BYMONTH=10\r
        END:STANDARD\r
        BEGIN:DAYLIGHT\r
        DTSTART:16010101T020000\r
        TZOFFSETFROM:+0100\r
        TZOFFSETTO:+0200\r
        RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=-1SU;BYMONTH=3\r
        END:DAYLIGHT\r
        END:VTIMEZONE\r

        """
        let text = cal(zone + """
        BEGIN:VEVENT\r
        DTSTART;TZID=Customized Time Zone:20270705T100000\r
        UID:summer\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        DTSTART;TZID=Customized Time Zone:20270104T100000\r
        UID:winter\r
        END:VEVENT\r

        """)
        let occ = ICS.occurrences(text, from: at("2027-01-01T00:00:00Z"), to: at("2027-12-31T00:00:00Z"))
        #expect(occ.map(\.start) == [at("2027-01-04T09:00:00Z"), at("2027-07-05T08:00:00Z")])
    }

    @Test func monthlyLastFridayWithACount() {
        let text = cal("""
        BEGIN:VEVENT\r
        DTSTART:20270129T150000Z\r
        RRULE:FREQ=MONTHLY;BYDAY=-1FR;COUNT=2\r
        UID:review\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        DTSTART:20261201T080000Z\r
        RRULE:FREQ=DAILY;INTERVAL=2\r
        UID:every-other-day\r
        END:VEVENT\r

        """)
        let occ = ICS.occurrences(text, from: at("2027-01-01T00:00:00Z"), to: at("2027-04-30T00:00:00Z")).filter { $0.uid == "review" }
        #expect(occ.map(\.start) == [at("2027-01-29T15:00:00Z"), at("2027-02-26T15:00:00Z")])
        let daily = ICS.occurrences(text, from: at("2026-12-07T00:00:00Z"), to: at("2026-12-08T23:00:00Z")).filter { $0.uid == "every-other-day" }
        #expect(daily.map(\.start) == [at("2026-12-07T08:00:00Z")])
    }

    @Test func skipsAllDayCancelledAndRulesItDoesNotKnow() {
        let text = cal("""
        BEGIN:VEVENT\r
        DTSTART;VALUE=DATE:20261208\r
        UID:holiday\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        DTSTART:20261208T100000Z\r
        STATUS:CANCELLED\r
        UID:cancelled\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        DTSTART:20261201T100000Z\r
        RRULE:FREQ=MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=-1\r
        UID:setpos\r
        END:VEVENT\r

        """)
        #expect(ICS.occurrences(text, from: at("2026-12-01T00:00:00Z"), to: at("2027-01-31T00:00:00Z")).isEmpty)
    }

    @Test func declinedByTheOwnerAndTheFirstMeetingCounts() {
        let text = cal("""
        X-WR-CALNAME:owner@example.com\r
        BEGIN:VEVENT\r
        DTSTART:20261208T100000Z\r
        UID:declined\r
        ATTENDEE;CN=Owner;PARTSTAT=DECLINED:mailto:owner@example.com\r
        ATTENDEE;PARTSTAT=ACCEPTED:mailto:guest@example.org\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        DTSTART:20261208T110000Z\r
        RRULE:FREQ=WEEKLY;BYDAY=WE;COUNT=1\r
        UID:odd-start\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        DTSTART:20260105T090000Z\r
        RRULE:FREQ=YEARLY;BYDAY=MO\r
        UID:mondays\r
        END:VEVENT\r

        """)
        let occ = ICS.occurrences(text, from: at("2026-12-07T00:00:00Z"), to: at("2026-12-10T00:00:00Z"))
        #expect(occ.first { $0.uid == "declined" }?.declined == true)
        // DTSTART is the one meeting, though it is a Tuesday and the rule says Wednesdays.
        #expect(occ.filter { $0.uid == "odd-start" }.map(\.start) == [at("2026-12-08T11:00:00Z")])
        // Yearly on Mondays: every Monday, not only January's.
        #expect(occ.filter { $0.uid == "mondays" }.map(\.start) == [at("2026-12-07T09:00:00Z")])
        let due = MeetingJoin.due([ICS.Occurrence(uid: "d", title: "x", start: at("2026-12-08T13:00:00Z"),
                                                  texts: ["https://zoom.us/j/1234567"], declined: true)],
                                  now: at("2026-12-08T12:59:30Z"), lead: 60)
        #expect(due.isEmpty)
    }

    @Test func unansweredInvitesGetNoCard() {
        let text = cal("""
        X-WR-CALNAME:owner@example.com\r
        BEGIN:VEVENT\r
        DTSTART:20261208T130000Z\r
        UID:unanswered\r
        ORGANIZER:mailto:guest@example.org\r
        ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:owner@example.com\r
        URL:https://zoom.us/j/1234567\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        DTSTART:20261208T130000Z\r
        UID:organised\r
        ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:owner@example.com\r
        ORGANIZER;CN=Owner:mailto:owner@example.com\r
        URL:https://zoom.us/j/2345678\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        DTSTART:20261208T130000Z\r
        UID:accepted\r
        ATTENDEE;PARTSTAT=ACCEPTED:mailto:owner@example.com\r
        ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:guest@example.org\r
        URL:https://zoom.us/j/3456789\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        DTSTART:20261208T130000Z\r
        UID:not-listed\r
        ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:guest@example.org\r
        URL:https://zoom.us/j/4567890\r
        END:VEVENT\r

        """)
        let occ = ICS.occurrences(text, from: at("2026-12-08T00:00:00Z"), to: at("2026-12-09T00:00:00Z"))
        #expect(Set(occ.filter(\.unanswered).map(\.uid)) == ["unanswered"])
        // The owner's answer can't be told (not on the list): the card still shows.
        let due = MeetingJoin.due(occ, now: at("2026-12-08T12:59:30Z"), lead: 60)
        #expect(due.count == 3)
        #expect(!due.contains { $0.link.code == "1234567" })
    }

    @Test func rulesWithNumbersOutOfRangeAreNotFollowed() {
        #expect(ICS.RRule("FREQ=YEARLY;BYMONTH=13;BYDAY=1SU") == nil)
        #expect(ICS.RRule("FREQ=YEARLY;BYMONTH=9223372036854775807;BYDAY=1SU") == nil)
        #expect(ICS.RRule("FREQ=MONTHLY;BYMONTHDAY=0") == nil)
        #expect(ICS.RRule("FREQ=MONTHLY;BYMONTHDAY=32") == nil)
        #expect(ICS.RRule("FREQ=MONTHLY;BYMONTHDAY=-9223372036854775808") == nil)
        #expect(ICS.RRule("FREQ=MONTHLY;BYDAY=6MO") == nil)
        #expect(ICS.RRule("FREQ=MONTHLY;BYDAY=-9223372036854775808MO") == nil)
        #expect(ICS.RRule("FREQ=DAILY;INTERVAL=0") == nil)
        #expect(ICS.RRule("FREQ=DAILY;INTERVAL=1001") == nil)
        #expect(ICS.RRule("FREQ=DAILY;COUNT=0") == nil)
        #expect(ICS.RRule("FREQ=DAILY;COUNT=99999999")?.count == 10_000)
        // In range: followed as before.
        #expect(ICS.RRule("FREQ=MONTHLY;INTERVAL=2;BYMONTHDAY=-1,15")?.byMonthDay == [-1, 15])
        #expect(ICS.RRule("FREQ=YEARLY;BYMONTH=3;BYDAY=-1SU")?.byMonth == [3])
        // Days and times never overflow on numbers no calendar has.
        #expect(ICS.Day.daysIn(2027, Int.max) == 31)
        #expect(ICS.Day(Int.max, Int.max, Int.max) == ICS.Day(99_999, 12, 31))
        #expect(ICS.LocalTime("2026-208T130000Z") == nil)
    }

    @Test func aCraftedFeedIsSkippedNotACrash() {
        let text = cal("""
        BEGIN:VTIMEZONE\r
        TZID:Made Up\r
        BEGIN:STANDARD\r
        DTSTART:16010101T020000\r
        TZOFFSETFROM:+0100\r
        TZOFFSETTO:+0000\r
        RRULE:FREQ=YEARLY;BYMONTH=9223372036854775807;BYDAY=1SU\r
        END:STANDARD\r
        END:VTIMEZONE\r
        BEGIN:VEVENT\r
        DTSTART;TZID=Made Up:20261208T130000\r
        RRULE:FREQ=MONTHLY;BYMONTHDAY=-9223372036854775808\r
        UID:bad-rule\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        DTSTART;TZID=Made Up:20261208T140000\r
        UID:plain\r
        END:VEVENT\r

        """)
        let occ = ICS.occurrences(text, from: at("2026-12-08T00:00:00Z"), to: at("2026-12-09T00:00:00Z"))
        #expect(occ.map(\.uid) == ["plain"])
        #expect(occ.first?.start == at("2026-12-08T14:00:00Z"))
    }

    // Calendars fold lines at 75 bytes, also in the middle of a character of several bytes.
    @Test func aFoldInsideACharacterStillReads() {
        let title = Array("会議".utf8)
        var bytes = Array("BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nDTSTART:20261208T130000Z\r\nUID:u\r\nSUMMARY:".utf8)
        bytes += title.prefix(1)
        bytes += Array("\r\n ".utf8)
        bytes += title.dropFirst()
        bytes += Array("\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n".utf8)
        let text = ICS.text(Data(bytes)) ?? ""
        let occ = ICS.occurrences(text, from: at("2026-12-08T00:00:00Z"), to: at("2026-12-09T00:00:00Z"))
        #expect(occ.first?.title == "会議")
        #expect(ICS.unfoldBytes(Data("a\r\n b\n\tc\r\nd".utf8)) == Data("abc\r\nd".utf8))
    }

    @Test func oldZoneRulesStop() {
        let text = cal("""
        BEGIN:VTIMEZONE\r
        TZID:Customized Time Zone\r
        BEGIN:STANDARD\r
        DTSTART:16010101T020000\r
        TZOFFSETFROM:-0400\r
        TZOFFSETTO:-0500\r
        RRULE:FREQ=YEARLY;BYDAY=-1SU;BYMONTH=10;UNTIL=20061029T060000Z\r
        END:STANDARD\r
        BEGIN:STANDARD\r
        DTSTART:20070101T020000\r
        TZOFFSETFROM:-0400\r
        TZOFFSETTO:-0500\r
        RRULE:FREQ=YEARLY;BYDAY=1SU;BYMONTH=11\r
        END:STANDARD\r
        BEGIN:DAYLIGHT\r
        DTSTART:20070101T020000\r
        TZOFFSETFROM:-0500\r
        TZOFFSETTO:-0400\r
        RRULE:FREQ=YEARLY;BYDAY=2SU;BYMONTH=3\r
        END:DAYLIGHT\r
        END:VTIMEZONE\r
        BEGIN:VEVENT\r
        DTSTART;TZID=Customized Time Zone:20261030T100000\r
        UID:late-october\r
        END:VEVENT\r

        """)
        // 30 Oct 2026 is still daylight time in New York (UTC-4).
        let occ = ICS.occurrences(text, from: at("2026-10-30T00:00:00Z"), to: at("2026-10-31T00:00:00Z"))
        #expect(occ.map(\.start) == [at("2026-10-30T14:00:00Z")])
    }

    @Test func daysAndWeekdays() {
        #expect(ICS.Day(2026, 12, 8).weekday == 2)   // a Tuesday
        #expect(ICS.Day(1970, 1, 1).n == 0)
        let (y, m, d) = ICS.Day(n: ICS.Day(2027, 2, 28).n + 1).ymd
        #expect(y == 2027 && m == 3 && d == 1)
        #expect(ICS.RRule.nth(-1, 5, 2027, 1) == ICS.Day(2027, 1, 29))
        #expect(ICS.RRule.nth(2, 0, 2027, 3) == ICS.Day(2027, 3, 14))
        #expect(ICS.offsetSeconds("-0530") == -19800)
    }

    @Test func linksAreHTTPSAndNeverShown() {
        let secret = "webcal://calendar.example.com/calendar/ical/me/private-s3cret/basic.ics"
        #expect(CalendarLink.url(secret)?.absoluteString == "https://calendar.example.com/calendar/ical/me/private-s3cret/basic.ics")
        #expect(CalendarLink.url("http://calendar.example.com/a.ics") == nil)
        #expect(CalendarLink.url("https://user@calendar.example.com/a.ics") == nil)
        #expect(!CalendarLink.label(secret).contains("s3cret"))
        #expect(CalendarLink.label(secret).hasPrefix("calendar.example.com"))
    }

    @Test func dueMeetingsFromALink() {
        let now = at("2026-12-08T12:59:10Z")
        let occ = [ICS.Occurrence(uid: "a", title: "Sync", start: at("2026-12-08T13:00:00Z"), texts: ["https://meet.google.com/abc-defg-hij"]),
                   ICS.Occurrence(uid: "b", title: "No link", start: at("2026-12-08T13:00:00Z"), texts: ["Room 4"]),
                   ICS.Occurrence(uid: "c", title: "Later", start: at("2026-12-08T15:00:00Z"), texts: ["https://zoom.us/j/1234567"])]
        let due = MeetingJoin.due(occ, now: now, lead: 60)
        #expect(due.map(\.title) == ["Sync"])
        // A meeting with a Zoom link and a Meet link, found in another order elsewhere, shares a key.
        let zoom = MeetingLink.parse("https://zoom.us/j/1234567")!, meet = MeetingLink.parse("https://meet.google.com/abc-defg-hij")!
        let a = MeetingJoin.Upcoming(title: "x", start: now, link: zoom, others: [zoom, meet])
        let b = MeetingJoin.Upcoming(title: "x", start: now, link: meet, others: [meet])
        #expect(!Set(a.keys).isDisjoint(with: b.keys))
        // The same meeting from macOS Calendar has the same key, so it gets one card.
        #expect(due.first?.key == MeetingJoin.Upcoming(title: "Sync", start: at("2026-12-08T13:00:00Z"),
                                                       link: MeetingLink.parse("https://meet.google.com/abc-defg-hij?authuser=0")!).key)
    }
}
