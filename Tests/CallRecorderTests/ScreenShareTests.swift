import Testing
@testable import CallRecorder

@Suite struct ScreenShareTests {
    /// A window: a bar 40 points tall on layer 0 unless said otherwise.
    func w(_ owner: String, _ name: String, height: Double = 40, layer: Int = 0) -> ScreenShare.Window {
        ScreenShare.Window(owner: owner, name: name, height: height, layer: layer)
    }

    @Test func seesTheSharingAppsOwnWindows() {
        #expect(ScreenShare.sharing([w("zoom.us", "Zoom Meeting", height: 800), w("zoom.us", "zoom share toolbar window")]) == "zoom.us")
        #expect(ScreenShare.sharing([w("Google Chrome", "meet.google.com is sharing your screen.")]) == "Google Chrome")
        #expect(ScreenShare.sharing([w("Arc", "meet.google.com is sharing a window.")]) == "Arc")
        #expect(ScreenShare.sharing([w("Microsoft Edge Dev", "teams.microsoft.com is sharing your screen.")]) == "Microsoft Edge Dev")
        #expect(ScreenShare.sharing([w("Brave Browser", "meet.google.com is sharing your entire screen.")]) == "Brave Browser")
        #expect(ScreenShare.sharing([w("Microsoft Teams", "Sharing control bar | Microsoft Teams")]) == "Microsoft Teams")
        #expect(ScreenShare.sharing([w("Firefox", "Firefox — Sharing Indicator")]) == "Firefox")
        #expect(ScreenShare.sharing([w("Slack", "Screen share", height: 60)]) == "Slack")
    }

    @Test func aTallBarOnAFloatingLayerStillCounts() {
        #expect(ScreenShare.sharing([w("Microsoft Teams", "Sharing toolbar", height: 300, layer: 3)]) == "Microsoft Teams")
        #expect(ScreenShare.sharing([w("Slack", "Slack screen share", height: 300, layer: 25)]) == "Slack")
    }

    @Test func notAMeetingOrATabAboutSharing() {
        #expect(ScreenShare.sharing([w("zoom.us", "Zoom Meeting", height: 800), w("zoom.us", "")]) == nil)
        #expect(ScreenShare.sharing([w("Google Chrome", "Meet - abc-defg-hij", height: 900), w("Safari", "How to share your screen", height: 900)]) == nil)
        #expect(ScreenShare.sharing([w("Slack", "Huddle")]) == nil)
        #expect(ScreenShare.sharing([]) == nil)
    }

    @Test func aFullWindowTitledLikeAShareBarIsNotOne() {
        #expect(ScreenShare.sharing([w("Microsoft Teams", "Sharing toolbar review | Microsoft Teams", height: 800)]) == nil)
        #expect(ScreenShare.sharing([w("Microsoft Teams", "Sharing control bar", height: 121)]) == nil)
        #expect(ScreenShare.sharing([w("Slack", "#screen share feedback - Slack", height: 700)]) == nil)
    }

    @Test func theBrowserWordingInAnotherAppIsNotAShare() {
        #expect(ScreenShare.sharing([w("Pages", "Why Zoom is sharing your screen")]) == nil)
        #expect(ScreenShare.sharing([w("Safari", "meet.google.com is sharing your screen.")]) == nil)
        #expect(ScreenShare.sharing([w("Notes", "Sharing indicator ideas")]) == nil)
        #expect(ScreenShare.sharing([w("Search", "x is sharing a window")]) == nil)   // "arc" inside a word
        #expect(ScreenShare.sharing([w("Google Chrome", "docs.google.com is sharing this tab.")]) == nil)
    }
}
