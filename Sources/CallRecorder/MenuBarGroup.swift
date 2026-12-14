import AppKit

/// One menu-bar icon for several small menu-bar apps on the same Mac.
///
/// Each app that includes this file and calls `join` announces itself (id, name, one status line)
/// every few seconds over a distributed notification. When it is the only one running it keeps
/// its own icon, so on a Mac with just one of them nothing changes. When several run, they all
/// hide their own icons and the one with the lowest id shows a single shared icon whose menu lists
/// each app with its status; choosing an app opens that app's own full menu at the pointer.
///
/// The file is self-contained: copy it unchanged into another app to add that app to the group.
/// Only names and status lines are shared, never menu contents, so keep the status line free of
/// secrets. Another process of the same user can post these notifications, so they can do no more
/// than open a menu, and an app with an alert (for example "recording") never hides its own icon.
/// An app hides its own icon only once the host's announcement lists it, so a host that stopped
/// (or an app that announces without showing an icon) can't leave it with no icon for long.
@MainActor
final class MenuBarGroup: NSObject, NSMenuDelegate {
    static let shared = MenuBarGroup()

    /// `seen` is uptime (it stops while the Mac sleeps, so nobody looks stale just after waking).
    /// `hosting`: the ids this member says it shows in its shared icon (empty unless it hosts).
    struct Member { var id: String; var name: String; var status: String; var alert: String; var seen: TimeInterval; var hosting: Set<String> }
    private static func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    private static let announce = Notification.Name("menubar-group.v1.announce")
    private static let show = Notification.Name("menubar-group.v1.show")
    private static let stale: TimeInterval = 20

    private let center = DistributedNotificationCenter.default()
    private var id = ""
    private var name = ""
    private var ownItem: NSStatusItem?
    private var state: (() -> (status: String, alert: String))?
    private var openOwnMenu: (() -> Void)?
    private var others: [String: Member] = [:]
    private var groupItem: NSStatusItem?
    private var timer: Timer?
    private var lastSent = ""

    /// - item: the app's own status item (hidden while the shared icon is shown elsewhere).
    /// - status: a short, non-secret status line and an alert ("" for none; while set, the app's
    ///   icon stays visible and the shared icon turns red with that text).
    /// - openMenu: show the app's full menu at the pointer (e.g. `menu.popUp(positioning:at:in:)`).
    func join(id: String, name: String, item: NSStatusItem,
              status: @escaping () -> (status: String, alert: String), openMenu: @escaping () -> Void) {
        self.id = id; self.name = name; ownItem = item; state = status; openOwnMenu = openMenu
        center.addObserver(self, selector: #selector(heard(_:)), name: Self.announce, object: nil)
        center.addObserver(self, selector: #selector(asked(_:)), name: Self.show, object: nil)
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick(force: false) } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.send(bye: true) }
        }
        tick(force: true)
    }

    /// Call when the status or alert changed, so the shared icon updates at once.
    /// `quiet`: a change that happens every second (a timer): others hear it at most every few seconds.
    func changed(quiet: Bool = false) { tick(force: !quiet) }

    private func clean(_ s: String) -> String { String(s.replacingOccurrences(of: "\t", with: " ").prefix(80)) }

    private func line() -> String {
        let s = state?() ?? (status: "", alert: "")
        let hosting = groupItem == nil ? "" : everyone.map(\.id).filter { $0 != id }.joined(separator: ",")
        return ["v1", id, clean(name), clean(s.status), clean(s.alert), hosting].joined(separator: "\t")
    }

    private func send(bye: Bool = false) {
        let msg = bye ? "v1-bye\t\(id)" : line()
        center.postNotificationName(Self.announce, object: msg, userInfo: nil, deliverImmediately: true)
        lastSent = msg
    }

    private var lastBeat: TimeInterval = 0
    private func tick(force: Bool) {
        guard !id.isEmpty else { return }
        let since = Self.now() - lastBeat
        if force || (line() != lastSent && since >= 4) || since >= 8 { send(); lastBeat = Self.now() }
        others = others.filter { Self.now() - $0.value.seen < Self.stale }
        arrange()
    }

    @objc private func heard(_ n: Notification) {
        guard let msg = n.object as? String else { return }
        let f = msg.components(separatedBy: "\t")
        if f.count == 2, f[0] == "v1-bye" { others[f[1]] = nil; arrange(); return }
        guard f.count >= 5, f[0] == "v1", !f[1].isEmpty, f[1] != id else { return }
        let isNew = others[f[1]] == nil
        let hosting = f.count > 5 ? Set(f[5].split(separator: ",").map(String.init)) : []
        others[f[1]] = Member(id: f[1], name: f[2], status: f[3], alert: f[4], seen: Self.now(), hosting: hosting)
        if isNew { send() }   // let a newcomer hear about us right away
        arrange()
    }

    @objc private func asked(_ n: Notification) {
        guard (n.object as? String) == id else { return }
        // Through the run loop, not the main queue: a menu opened from a main-queue block holds up
        // all main-queue work until it closes.
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { self.openOwnMenu?() } }
    }

    private var everyone: [Member] {
        let s = state?() ?? (status: "", alert: "")
        let me = Member(id: id, name: name, status: s.status, alert: s.alert, seen: Self.now(), hosting: [])
        return ([me] + others.values).sorted { $0.id < $1.id }
    }

    private var mode = ""
    private func note(_ m: String) { if m != mode { mode = m; Log.write("menu-bar group: \(m)") } }

    private func arrange() {
        let all = everyone
        note(all.count == 1 ? "alone, own icon" : (all[0].id == id ? "hosting \(all.map(\.name))" : "member, hosted by \(all[0].name)"))
        let myAlert = !(state?().alert ?? "").isEmpty
        if all.count == 1 {
            ownItem?.isVisible = true
            if let g = groupItem { if let m = g.menu { menuClosed(m) }; NSStatusBar.system.removeStatusItem(g); groupItem = nil }
            return
        }
        let host = all[0].id == id
        // An alert (such as recording) keeps the app's own icon on screen whoever hosts; otherwise
        // it hides only once the host says it shows this app.
        let showOwn = !host && (myAlert || !all[0].hosting.contains(id))
        // A hidden icon's menu is not open, even if macOS never reported it closed (it may not when
        // the icon hides under it): left counted, every reopen would be taken for a menu-bar click.
        if !showOwn, let m = ownItem?.menu { menuClosed(m) }
        ownItem?.isVisible = showOwn
        if host {
            if groupItem == nil {
                let g = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                g.autosaveName = "menubar-group"   // keeps the place it was dragged to
                let m = NSMenu(); m.delegate = self; g.menu = m
                groupItem = g
            }
            let alerts = all.filter { !$0.alert.isEmpty }
            if let b = groupItem?.button {
                let sym = alerts.isEmpty ? "square.grid.2x2" : "record.circle.fill"
                let img = NSImage(systemSymbolName: sym, accessibilityDescription: "Menu bar apps")
                if alerts.isEmpty { b.image = img; b.image?.isTemplate = true; b.title = "" }
                else {
                    b.image = img?.withSymbolConfiguration(.init(paletteColors: [.systemRed])); b.image?.isTemplate = false
                    b.title = " " + alerts.map(\.alert).joined(separator: " · ")
                }
                b.toolTip = all.map { "\($0.name): \($0.status)" }.joined(separator: "\n")
            }
        } else if let g = groupItem {
            if let m = g.menu { menuClosed(m) }; NSStatusBar.system.removeStatusItem(g); groupItem = nil
        }
        if host && line() != lastSent { send(); lastBeat = Self.now() }   // tell members at once that they are shown
    }

    // MARK: telling a menu-bar click from "open the app again"
    /// Uptime when a menu of this app (its own, the shared one, or one at the pointer) last opened
    /// and last closed, and the menus open now.
    private var lastMenuOpen: TimeInterval = -.infinity
    private var lastMenuClose: TimeInterval = -.infinity
    private var openMenus: Set<ObjectIdentifier> = []
    /// A menu of this app is open now. Counted only while a menu is tracking (the main run loop is
    /// in event-tracking mode), so an entry left behind by a menu that was never reported closed
    /// can't keep the menu at the pointer from opening for good.
    var menuOpen: Bool { !openMenus.isEmpty && RunLoop.main.currentMode == .eventTracking }
    func menuOpened(_ m: NSMenu) { lastMenuOpen = Self.now(); openMenus.insert(ObjectIdentifier(m)) }
    func menuClosed(_ m: NSMenu) {
        if openMenus.remove(ObjectIdentifier(m)) != nil { lastMenuClose = Self.now() }
    }

    /// Whether the pointer is on this app's icon or on the shared icon it shows.
    func pointerOnIcon() -> Bool {
        let p = NSEvent.mouseLocation
        return [ownItem, groupItem].contains { item in
            guard let item, item.isVisible, let w = item.button?.window else { return false }
            return w.frame.contains(p)
        }
    }

    /// A reopen at uptime `at` was a click on the menu-bar icon (which opens the menu) rather than
    /// the app opened again from Finder or Spotlight (which shows its window). The pointer on the
    /// icon counts only with the mouse button down, so a Spotlight launch with the pointer resting
    /// there still opens the window.
    func reopenIsMenuClick(at: TimeInterval) -> Bool {
        Self.isMenuClick(reopenAt: at, lastMenuOpen: lastMenuOpen, lastMenuClose: lastMenuClose, menuOpen: !openMenus.isEmpty,
                         clickOnIcon: NSEvent.pressedMouseButtons & 1 != 0 && pointerOnIcon())
    }

    /// What the reopen handler logs, to tell on a Mac how a click and a reopen arrive.
    func reopenFacts(at: TimeInterval) -> String {
        String(format: "menus open %d, since menu opened %.2fs, since closed %.2fs, button down %@, pointer on icon %@",
               openMenus.count, at - lastMenuOpen, at - lastMenuClose,
               NSEvent.pressedMouseButtons & 1 != 0 ? "yes" : "no", pointerOnIcon() ? "yes" : "no")
    }

    /// A menu opened within a second of the reopen (either side), is open, or closed just before it
    /// (if macOS holds the reopen until the menu closes): the reopen came from the click.
    nonisolated static func isMenuClick(reopenAt: TimeInterval, lastMenuOpen: TimeInterval, lastMenuClose: TimeInterval,
                                        menuOpen: Bool, clickOnIcon: Bool) -> Bool {
        clickOnIcon || menuOpen || abs(reopenAt - lastMenuOpen) < 1
            || (reopenAt >= lastMenuClose && reopenAt - lastMenuClose < 1)
    }

    func menuWillOpen(_ m: NSMenu) { menuOpened(m) }
    func menuDidClose(_ m: NSMenu) { menuClosed(m) }

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        for a in everyone {
            let it = NSMenuItem(title: a.status.isEmpty ? a.name : "\(a.name) — \(a.status)", action: #selector(pick(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = a.id
            if !a.alert.isEmpty { it.image = NSImage(systemSymbolName: "record.circle.fill", accessibilityDescription: nil) }
            m.addItem(it)
        }
        m.addItem(.separator())
        let hint = NSMenuItem(title: "Choose an app to open its menu", action: nil, keyEquivalent: "")
        hint.isEnabled = false
        m.addItem(hint)
    }

    @objc private func pick(_ s: NSMenuItem) {
        guard let target = s.representedObject as? String else { return }
        // This menu is closing: don't let it count as open when this app's own menu is asked for.
        if let m = s.menu { menuClosed(m) }
        // After this menu has closed, open the chosen app's own menu where the pointer is (through
        // the run loop, see `asked`).
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated {
                if target == self.id { self.openOwnMenu?() }
                else { self.center.postNotificationName(Self.show, object: target, userInfo: nil, deliverImmediately: true) }
            }
        }
    }
}
