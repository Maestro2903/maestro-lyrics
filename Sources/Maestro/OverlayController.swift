import AppKit
import SwiftUI
import QuartzCore

/// Creates one borderless, click-through overlay per display, keeps them
/// positioned, elevates them over the lock screen via SkyLight, and shows or
/// hides them according to lock state + the "Non-lockscreen Visibility" setting.
@MainActor
final class OverlayController {
    private var panels: [CGDirectDisplayID: NSPanel] = [:]
    private var displayLink: CADisplayLink?
    private var floatingPanel: NSPanel?
    private let engine: SyncEngine
    private let settings = AppSettings.shared

    private(set) var screenLocked = false

    /// Mirror lock state to the view layer through one path, so the two copies
    /// cannot drift apart.
    private func setLocked(_ value: Bool) {
        screenLocked = value
        ScreenState.shared.set(locked: value)
    }

    /// The lock notifications only fire on transitions, so a process that starts
    /// while already locked would otherwise believe it is unlocked forever.
    private func seedLockState() {
        guard let info = CGSessionCopyCurrentDictionary() as? [String: Any] else { return }
        // "On console" stays true on a locked Mac, so it cannot answer this. The
        // locked key is present only while the screen is locked.
        setLocked((info["CGSSessionScreenIsLocked"] as? Bool) ?? false)
    }
    /// User's manual show/hide on top of the automatic rules.
    private(set) var userWantsOverlay = true

    init(engine: SyncEngine) {
        self.engine = engine

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        // Lock state comes from the distributed (system-wide) notification center.
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(screenLockedNote),
                        name: .init("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(screenUnlockedNote),
                        name: .init("com.apple.screenIsUnlocked"), object: nil)
    }

    // MARK: - Public control

    func start() {
        seedLockState()
        rebuild()          // binds the display link for whichever mode is active
        applyVisibility()
    }

    /// Update the lyric highlight once per screen refresh rather than on a
    /// fixed 30 fps timer: on a 120 Hz panel that is ~8 ms and vsync-aligned,
    /// which is the finest granularity anything on screen can actually show.
    /// A display link is bound to one specific view. When the panel set changes
    /// (a mode switch, a display being unplugged) that view is deallocated and
    /// the link silently stops firing - so it must be rebound every time, and
    /// must fall back to the timer when there is no view to bind to. Otherwise
    /// the lyric clock stops dead and only a relaunch recovers it.
    private func rebindDisplayLink(to view: NSView?) {
        displayLink?.invalidate()
        displayLink = nil
        guard let view else {
            engine.useTimerTiming()
            return
        }
        let link = view.displayLink(target: self, selector: #selector(step))
        link.add(to: .main, forMode: .common)
        displayLink = link
        engine.useDisplayLinkTiming()
    }

    @objc private func step() { engine.tick() }

    func toggle() {
        userWantsOverlay.toggle()
        applyVisibility()
    }

    var isVisible: Bool { userWantsOverlay && shouldBeVisible }

    /// Full screen: always on the lock screen, and when unlocked only if
    /// enabled. The floating window is a normal-level window that is never
    /// handed to SkyLight, so it physically cannot appear over the lock screen
    /// and is shown only while unlocked.
    private var shouldBeVisible: Bool {
        if settings.overlayMode == .floating { return !screenLocked }
        return screenLocked ? true : settings.showWhenUnlocked
    }

    func settingsChanged() { rebuild(); applyVisibility() }

    // MARK: - Panels

    private func rebuild() {
        if settings.overlayMode == .floating { rebuildFloating(); return }
        // Leaving floating mode: drop the single draggable panel.
        dropFloatingPanel()

        let wanted = NSScreen.screens.reduce(into: [CGDirectDisplayID: NSScreen]()) { acc, screen in
            if let id = screen.displayID, !settings.disabledDisplays.contains(id) { acc[id] = screen }
        }

        // Drop panels for displays that vanished or were disabled.
        for (id, panel) in panels where wanted[id] == nil {
            panel.orderOut(nil)
            panels[id] = nil
        }
        // Create/refresh panels for wanted displays.
        for (id, screen) in wanted {
            let panel = panels[id] ?? makePanel(for: id)
            panels[id] = panel
            position(panel, on: screen)
        }
        rebindDisplayLink(to: panels.values.first?.contentView)
    }

    /// A single small, draggable window instead of the edge-to-edge overlay -
    /// far less intrusive when you are working.
    private func rebuildFloating() {
        // Full-screen panels are not wanted in this mode; release the elevated
        // SkyLight space with them rather than leaving an empty one live.
        for (id, panel) in panels { panel.orderOut(nil); panels[id] = nil }
        SkyLightOperator.shared.teardown()

        if floatingPanel == nil {
            let size = settings.floatingSize ?? CGSize(width: 460, height: 220)
            let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                                styleMask: [.borderless, .nonactivatingPanel, .resizable],
                                backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            // AppKit draws the window shadow around the full rectangular frame,
            // which shows up as a box outline around the rounded glass panel's
            // transparent margin. The view draws its own shadow that follows the
            // real shape instead.
            panel.hasShadow = false
            panel.isFloatingPanel = true
            panel.hidesOnDeactivate = false
            panel.isMovableByWindowBackground = true   // drag it anywhere
            panel.minSize = NSSize(width: 340, height: 165)
            panel.maxSize = NSSize(width: 1600, height: 900)
            panel.ignoresMouseEvents = false           // so it can be grabbed
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

            let host = NSHostingView(rootView: FloatingPlayerView(engine: engine, settings: settings))
            host.wantsLayer = true
            host.layer?.backgroundColor = .clear
            host.autoresizingMask = [.width, .height]
            panel.contentView = host

            // Restore the last position, but only if it still lands on an
            // attached display - otherwise unplugging a monitor strands the
            // window offscreen with no way to get it back.
            if let saved = settings.floatingOrigin,
               Self.isOnScreen(origin: saved, size: panel.frame.size) {
                panel.setFrameOrigin(saved)
            } else {
                panel.setFrameOrigin(defaultFloatingOrigin(for: panel.frame.size))
            }
            NotificationCenter.default.addObserver(
                self, selector: #selector(floatingMoved(_:)),
                name: NSWindow.didMoveNotification, object: panel)
            NotificationCenter.default.addObserver(
                self, selector: #selector(floatingResized(_:)),
                name: NSWindow.didResizeNotification, object: panel)

            floatingPanel = panel
            Log.line("floating window created")
        }
        rebindDisplayLink(to: floatingPanel?.contentView)
    }

    @objc private func floatingMoved(_ note: Notification) {
        guard let w = note.object as? NSWindow, w === floatingPanel else { return }
        settings.saveFloatingOrigin(w.frame.origin)
    }

    @objc private func floatingResized(_ note: Notification) {
        guard let w = note.object as? NSWindow, w === floatingPanel else { return }
        settings.saveFloatingSize(w.frame.size)
    }

    private func dropFloatingPanel() {
        guard let f = floatingPanel else { return }
        NotificationCenter.default.removeObserver(self, name: NSWindow.didMoveNotification, object: f)
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResizeNotification, object: f)
        f.orderOut(nil)
        floatingPanel = nil
    }

    /// True when the rect would land on some attached display.
    private static func isOnScreen(origin: CGPoint, size: CGSize) -> Bool {
        let rect = CGRect(origin: origin, size: size)
        return NSScreen.screens.contains { $0.frame.intersects(rect) }
    }

    private func defaultFloatingOrigin(for size: CGSize) -> CGPoint {
        let vf = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        return CGPoint(x: vf.maxX - size.width - 20, y: vf.minY + 40)
    }

    private func makePanel(for id: CGDirectDisplayID) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 200),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary,
                                    .fullScreenAuxiliary, .ignoresCycle]

        let host = NSHostingView(rootView: OverlayRoot(engine: engine, settings: settings))
        host.autoresizingMask = [.width, .height]
        panel.contentView = host

        // Realise the window number, then hand it to SkyLight for lock-screen level.
        panel.orderFrontRegardless()
        SkyLightOperator.shared.elevate(panel, to: .screenLock)
        Log.line("overlay created for display \(id)")
        return panel
    }

    private func position(_ panel: NSPanel, on screen: NSScreen) {
        // Cover the whole display so the word stack sits dead centre.
        panel.setFrame(screen.frame, display: true)
    }

    private func applyVisibility() {
        let show = userWantsOverlay && shouldBeVisible
        var windows: [NSPanel] = Array(panels.values)
        if let floatingPanel { windows.append(floatingPanel) }
        for panel in windows {
            if show { panel.orderFrontRegardless() } else { panel.orderOut(nil) }
        }
    }

    // MARK: - Notifications

    @objc private func screensChanged() { rebuild(); applyVisibility() }

    @objc private func screenLockedNote() {
        setLocked(true)
        Log.line(settings.overlayMode == .floating
                 ? "screen locked -> floating window hidden (not lock-screen capable)"
                 : "screen locked -> overlay on")
        applyVisibility()
    }

    @objc private func screenUnlockedNote() {
        setLocked(false)
        Log.line("screen unlocked -> overlay \(shouldBeVisible ? "on" : "off")")
        applyVisibility()
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}
