import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let engine = SyncEngine()
    private let settings = AppSettings.shared
    private lazy var overlay = OverlayController(engine: engine)
    private let power = PowerAssertion()
    private var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.setActivationPolicy(.accessory)

        guard Self.claimSingleInstance() else {
            Log.line("another Maestro instance is running, exiting this one")
            NSApp.terminate(nil)
            return
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "music.note.list", accessibilityDescription: "Maestro")
            button.image?.isTemplate = true
        }
        let menu = NSMenu()
        menu.delegate = self
        // Without this AppKit re-enables every item with a valid target after
        // menuNeedsUpdate returns, silently undoing our isEnabled decisions.
        menu.autoenablesItems = false
        statusItem.menu = menu

        engine.offsetMs = settings.offsetMs
        engine.romanize = settings.romanize
        if settings.keepScreenAwake { power.setActive(true) }

        engine.start()
        overlay.start()
    }

    /// Only one Maestro should drive the overlay.
    private static func claimSingleInstance() -> Bool {
        let me = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(
            withBundleIdentifier: Bundle.main.bundleIdentifier ?? "com.maestro.lyrics")
        return !others.contains { $0.processIdentifier != me }
    }

    // MARK: - Menu

    /// Everyday switches on top, choices in groups, timing and quitting last.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let np = engine.nowPlaying
        let song = disabled(np.hasTrack ? np.title : "Nothing playing")
        song.attributedTitle = songTitle(np)
        if np.hasTrack, let art = ArtworkColorSync.shared.artwork { song.image = thumbnail(art) }
        menu.addItem(song)
        menu.addItem(.separator())

        check(add(menu, "Show Lyrics", #selector(toggleOverlay), key: "l"), overlay.isVisible)
        let unlocked = add(menu, "Also When Unlocked", #selector(toggleUnlocked))
        check(unlocked, settings.showWhenUnlocked)
        unlocked.isEnabled = settings.overlayMode == .fullScreen
        check(add(menu, "Keep Screen Awake", #selector(toggleAwake)), power.active)
        menu.addItem(.separator())

        group(menu, "Style", "textformat", now: settings.displayStyle.rawValue) { sub in
            for style in AppSettings.DisplayStyle.allCases {
                pick(sub, style.rawValue, #selector(pickStyle(_:)), style.rawValue, settings.displayStyle == style)
            }
            sub.addItem(.separator())
            check(add(sub, "Kinetic Motion", #selector(toggleKinetic)), settings.kineticMotion)
            let slab = add(sub, "White Highlight", #selector(toggleRansomHighlight))
            check(slab, settings.ransomHighlight)
            slab.isEnabled = settings.displayStyle.usesCutouts
            slab.toolTip = "For Ransom Note."
        }
        group(menu, "Text", "textformat.size", now: settings.fontChoice.rawValue) { sub in
            for choice in AppSettings.FontChoice.allCases {
                pick(sub, choice.rawValue, #selector(pickFont(_:)), choice.rawValue, settings.fontChoice == choice)
            }
            sub.addItem(.separator())
            for (name, size) in [("Small", 40.0), ("Medium", 52.0), ("Large", 64.0), ("Extra Large", 78.0), ("Huge", 92.0)] {
                pick(sub, name, #selector(pickSize(_:)), size, abs(settings.fontSize - size) < 0.5)
            }
            sub.addItem(.separator())
            let roman = add(sub, "Romanize Other Scripts", #selector(toggleRomanize))
            check(roman, settings.romanize)
            roman.toolTip = "Shows Tamil, Hindi, Japanese and others in Latin letters."
        }
        group(menu, "Colors", "paintpalette", now: settings.artworkColorSync ? "From Album Art" : "My Own") { sub in
            check(add(sub, "From Album Art", #selector(toggleArtwork)), settings.artworkColorSync)
            sub.addItem(.separator())
            swatch(add(sub, "Lyrics…", #selector(pickLyricColor)), settings.lyricColor)
            swatch(add(sub, "Highlight…", #selector(pickHighlightColor)), settings.highlightColor)
            swatch(add(sub, "Words Further Away…", #selector(pickSecondaryColor)), settings.secondaryColor)
            sub.addItem(.separator())
            add(sub, "Reset Colors", #selector(resetColors))
        }
        group(menu, "Where", "macwindow", now: settings.overlayMode.rawValue) { sub in
            for mode in AppSettings.OverlayMode.allCases {
                pick(sub, mode.rawValue, #selector(pickMode(_:)), mode.rawValue, settings.overlayMode == mode)
            }
            sub.addItem(.separator())
            sub.addItem(header("Displays"))
            for screen in NSScreen.screens {
                guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
                else { continue }
                pick(sub, screen.localizedName, #selector(toggleDisplay(_:)), NSNumber(value: id),
                     !settings.disabledDisplays.contains(id)).isEnabled = settings.overlayMode == .fullScreen
            }
        }
        group(menu, "Lock Screen", "lock", now: settings.lockBackdrop.rawValue) { sub in
            sub.addItem(header("Darken the Wallpaper"))
            for mode in AppSettings.LockBackdrop.allCases {
                let item = pick(sub, mode.rawValue, #selector(pickBackdrop(_:)), mode.rawValue, settings.lockBackdrop == mode)
                item.isEnabled = settings.overlayMode == .fullScreen
                if mode == .full { item.toolTip = "Also dims the clock and password field." }
            }
        }
        group(menu, "Timing", "metronome", now: settings.offsetMs == 0 ? "In Sync" : String(format: "%+d ms", settings.offsetMs)) { sub in
            add(sub, "Lyrics Earlier", #selector(nudgeEarlier), key: "[")
            add(sub, "Lyrics Later", #selector(nudgeLater), key: "]")
            sub.addItem(.separator())
            add(sub, "Reset", #selector(resetSync)).isEnabled = settings.offsetMs != 0
        }
        menu.addItem(.separator())
        add(menu, "Quit Maestro", #selector(quit), key: "q")
    }

    // MARK: - Actions

    @objc private func toggleOverlay() { overlay.toggle() }
    @objc private func toggleUnlocked() {
        settings.showWhenUnlocked.toggle(); overlay.settingsChanged()
    }
    @objc private func toggleAwake() {
        power.setActive(!power.active); settings.keepScreenAwake = power.active
    }
    @objc private func pickStyle(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let style = AppSettings.DisplayStyle(rawValue: raw) { settings.displayStyle = style }
    }
    @objc private func resetColors() { settings.resetColors() }
    @objc private func pickBackdrop(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let mode = AppSettings.LockBackdrop(rawValue: raw) { settings.lockBackdrop = mode }
    }
    @objc private func pickMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = AppSettings.OverlayMode(rawValue: raw) else { return }
        settings.overlayMode = mode
        overlay.settingsChanged()
    }
    @objc private func toggleRansomHighlight() { settings.ransomHighlight.toggle() }
    @objc private func toggleKinetic() { settings.kineticMotion.toggle() }
    @objc private func pickLyricColor()     { openColorPanel(slot: .lyric) }
    @objc private func pickHighlightColor() { openColorPanel(slot: .highlight) }
    @objc private func pickSecondaryColor() { openColorPanel(slot: .secondary) }

    private enum ColorSlot { case lyric, highlight, secondary }
    private static var editingSlot: ColorSlot = .lyric

    private func openColorPanel(slot: ColorSlot) {
        Self.editingSlot = slot
        let panel = NSColorPanel.shared
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        panel.color = NSColor(Color(hex: currentHex(for: slot)))
        panel.isContinuous = true
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func currentHex(for slot: ColorSlot) -> String {
        switch slot {
        case .lyric: return settings.lyricColor
        case .highlight: return settings.highlightColor
        case .secondary: return settings.secondaryColor
        }
    }

    @objc private func colorChanged(_ sender: NSColorPanel) {
        let hex = Color.hexString(sender.color)
        switch Self.editingSlot {
        case .lyric: settings.lyricColor = hex
        case .highlight: settings.highlightColor = hex
        case .secondary: settings.secondaryColor = hex
        }
        // Manual colours only take effect with Auto Sync off.
        if settings.artworkColorSync { settings.artworkColorSync = false }
    }

    @objc private func toggleArtwork() {
        settings.artworkColorSync.toggle()
        ArtworkColorSync.shared.update(for: engine.nowPlaying)
    }
    @objc private func toggleRomanize() {
        settings.romanize.toggle(); engine.romanize = settings.romanize
    }
    @objc private func pickFont(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let choice = AppSettings.FontChoice(rawValue: raw) { settings.fontChoice = choice }
    }
    @objc private func pickSize(_ sender: NSMenuItem) {
        if let size = sender.representedObject as? Double { settings.fontSize = size }
    }
    @objc private func toggleDisplay(_ sender: NSMenuItem) {
        guard let id = (sender.representedObject as? NSNumber)?.uint32Value else { return }
        if settings.disabledDisplays.contains(id) { settings.disabledDisplays.remove(id) }
        else { settings.disabledDisplays.insert(id) }
        overlay.settingsChanged()
    }
    @objc private func nudgeEarlier() { settings.offsetMs += 100; engine.offsetMs = settings.offsetMs }
    @objc private func nudgeLater()   { settings.offsetMs -= 100; engine.offsetMs = settings.offsetMs }
    @objc private func resetSync()    { settings.offsetMs = 0; engine.offsetMs = 0 }
    @objc private func quit()         { NSApp.terminate(nil) }

    // MARK: - Menu helpers

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }
    private func check(_ item: NSMenuItem, _ on: Bool) { item.state = on ? .on : .off }

    /// One of several choices, ticked when it is the current one.
    @discardableResult
    private func pick(_ menu: NSMenu, _ title: String, _ action: Selector, _ value: Any, _ on: Bool) -> NSMenuItem {
        let item = add(menu, title, action)
        item.representedObject = value
        check(item, on)
        return item
    }

    /// A submenu that says what is chosen in it, so it need not be opened to know.
    private func group(_ menu: NSMenu, _ title: String, _ symbol: String, now: String, _ fill: (NSMenu) -> Void) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        let text = NSMutableAttributedString(string: title, attributes: [.font: NSFont.menuFont(ofSize: 0)])
        text.append(NSAttributedString(string: "  \(now)", attributes: [
            .font: NSFont.menuFont(ofSize: 0), .foregroundColor: NSColor.secondaryLabelColor]))
        item.attributedTitle = text
        let sub = NSMenu()
        sub.autoenablesItems = false
        fill(sub)
        item.submenu = sub
        menu.addItem(item)
    }

    /// The song, with the artist and how its lyrics are doing underneath.
    private func songTitle(_ np: NowPlaying) -> NSAttributedString {
        let text = NSMutableAttributedString(string: np.hasTrack ? np.title : "Nothing Playing", attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.labelColor])
        let under = np.hasTrack ? "\(np.artist)\n\(engine.status)" : "Play a song in Spotify or Music"
        text.append(NSAttributedString(string: "\n\(under)", attributes: [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]))
        return text
    }

    private func thumbnail(_ art: NSImage) -> NSImage {
        NSImage(size: NSSize(width: 40, height: 40), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).addClip()
            art.draw(in: rect)
            return true
        }
    }

    /// Small grey section label.
    private func header(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold),
            .foregroundColor: NSColor.secondaryLabelColor
        ])
        return item
    }

    /// Attach a rounded colour chip to a menu item.
    private func swatch(_ item: NSMenuItem, _ hex: String) {
        let size = NSSize(width: 12, height: 12)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor(Color(hex: hex)).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3).fill()
            return true
        }
        item.image = image
    }
    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }
}
