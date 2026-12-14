import AppKit

/// Whether a call app is sharing the screen right now, told from the small windows sharing apps
/// show while they share (Zoom's share toolbar, a browser's "… is sharing your screen" bar, Teams'
/// sharing control bar…). macOS's own screen-capture indicator can't tell: Call Recorder's own
/// screen recording turns it on. Window names need Screen Recording access, which recording has.
/// Best effort: an app it doesn't know is not seen (the badge is also asked to stay out of shares);
/// Safari shows no such window, so a Meet shared from Safari is not seen.
enum ScreenShare {
    /// What is looked at of a window on screen: its app, its title, how tall it is (points) and
    /// its layer (0 for an ordinary window; toolbars and bars that float sit above).
    struct Window {
        var owner: String
        var name: String
        var height: Double
        var layer: Int
    }

    /// The app sharing the screen ("Zoom", "Google Chrome"…), or nil. On screen windows only.
    static func app() -> String? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        let me = getpid()
        let windows = list.compactMap { w -> Window? in
            guard (w[kCGWindowOwnerPID as String] as? Int32) != me else { return nil }
            let bounds = w[kCGWindowBounds as String] as? [String: Any]
            return Window(owner: w[kCGWindowOwnerName as String] as? String ?? "",
                          name: w[kCGWindowName as String] as? String ?? "",
                          // Unknown height: taken as a full window, not as a bar.
                          height: (bounds?["Height"] as? NSNumber)?.doubleValue ?? .infinity,
                          layer: (w[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0)
        }
        return sharing(windows)
    }

    /// The owner of the first window that shows a share going on, or nil.
    static func sharing(_ windows: [Window]) -> String? {
        windows.first { isShareWindow($0) }?.owner
    }

    /// Browsers whose "… is sharing your screen" bar (or Firefox's sharing indicator) is known,
    /// by a word of the app's name ("Google Chrome", "Microsoft Edge Dev", "Brave Browser").
    static let browsers: Set<String> = ["chrome", "edge", "arc", "brave", "firefox", "opera", "vivaldi", "chromium"]

    static func isShareWindow(_ w: Window) -> Bool {
        let o = w.owner.lowercased(), n = w.name.lowercased()
        guard !n.isEmpty else { return false }
        // A bar or a toolbar, not a meeting or a channel whose title happens to say the same.
        let bar = w.height <= 120 || w.layer != 0
        if o.contains("zoom"), n.contains("share toolbar") || n.contains("share statusbar") || n.contains("sharing frame") { return true }
        if o.contains("teams"), bar, n.contains("sharing control bar") || n.contains("sharing toolbar") { return true }
        if o.contains("webex"), n.contains("you're sharing") || n.contains("you’re sharing") || n.contains("sharing content") { return true }
        if o.contains("slack"), bar, n.contains("screen share") { return true }
        // Chrome, Edge, Arc, Brave…: "meet.google.com is sharing your screen." / "… a window."
        // Firefox: "Firefox — Sharing Indicator". Only a browser's own window: any other app's
        // document can be titled like this.
        let browser = o.split(whereSeparator: { !$0.isLetter }).contains { browsers.contains(String($0)) }
        if browser, n.contains(" is sharing your screen") || n.contains(" is sharing a window")
            || n.contains(" is sharing your entire screen") || n.contains("sharing indicator") { return true }
        return false
    }
}
