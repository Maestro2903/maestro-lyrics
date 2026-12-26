import AppKit
import Combine

/// The user's choices, kept in UserDefaults.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    /// How much of the lock screen to darken.
    ///
    /// The macOS lock screen - wallpaper, clock and password field - is all
    /// drawn at SkyLight absolute level 300, and our overlay sits at 400 above
    /// it. There is no layer in between, so hiding the wallpaper necessarily
    /// means drawing over the login UI as well. Hence a choice rather than a
    /// fixed answer.
    enum LockBackdrop: String, CaseIterable {
        case off = "Off"
        case lyricsOnly = "Behind Lyrics Only"   // bottom band; login UI untouched
        case keepLoginVisible = "Hide Wallpaper" // dark, with gaps for clock + password
        case full = "Full Black"                 // everything, login UI dimmed too
    }

    /// Where the lyrics are shown.
    enum OverlayMode: String, CaseIterable {
        case fullScreen = "Full Screen"      // edge-to-edge, click-through
        case floating = "Floating Window"    // small draggable panel
    }

    /// How the word stack is drawn.
    enum DisplayStyle: String, CaseIterable {
        case ship = "Ship"                     // 3D drifting wall of words
        case fisheye = "Fisheye"               // convex lens stack
        case fisheyeVisual = "Fisheye Visual"  // lens + symbols
        case visual = "Visual"                 // words paired with symbols
        case ransom = "Ransom Note"            // letters as photographed paper cuttings
        var usesLens: Bool { self == .fisheye || self == .fisheyeVisual }
        var usesSymbols: Bool { self == .visual || self == .fisheyeVisual }
        var usesCutouts: Bool { self == .ransom }
    }

    /// Typeface used for the overlay.
    enum FontChoice: String, CaseIterable {
        case sfRounded = "SF Rounded"
        case sfPro = "SF Pro"
        case avenirNext = "Avenir Next"
        case helveticaNeue = "Helvetica Neue"
        case newYork = "New York"
    }

    @Published var showWhenUnlocked: Bool { didSet { d.set(showWhenUnlocked, forKey: "showWhenUnlocked") } }
    @Published var keepScreenAwake: Bool { didSet { d.set(keepScreenAwake, forKey: "keepScreenAwake") } }
    @Published var displayStyle: DisplayStyle { didSet { d.set(displayStyle.rawValue, forKey: "displayStyle") } }
    /// Manual palette, used when Auto Sync is off. Stored as hex.
    @Published var lyricColor: String     { didSet { d.set(lyricColor, forKey: "lyricColor") } }
    @Published var highlightColor: String { didSet { d.set(highlightColor, forKey: "highlightColor") } }
    @Published var secondaryColor: String { didSet { d.set(secondaryColor, forKey: "secondaryColor") } }
    @Published var romanize: Bool        { didSet { d.set(romanize, forKey: "romanizeLyrics") } }
    @Published var overlayMode: OverlayMode { didSet { d.set(overlayMode.rawValue, forKey: "overlayMode") } }
    /// Dim the desktop/wallpaper behind the lyrics while the screen is locked.
    @Published var lockBackdrop: LockBackdrop { didSet { d.set(lockBackdrop.rawValue, forKey: "lockBackdropMode") } }
    /// Remembered position of the floating window. Deliberately NOT @Published:
    /// it is written on every frame of a drag and no view reads it, so
    /// publishing would re-render the whole overlay on each mouse-move.
    /// nil means "never placed", which a zero-valued CGPoint cannot express -
    /// (0, 0) and negative origins are both legitimate on multi-display setups.
    private(set) var floatingOrigin: CGPoint?

    /// Remembered size of the floating window. Same reasoning as the origin:
    /// written continuously while resizing and read by no view.
    private(set) var floatingSize: CGSize?

    func saveFloatingSize(_ size: CGSize) {
        floatingSize = size
        d.set(Double(size.width), forKey: "floatingW")
        d.set(Double(size.height), forKey: "floatingH")
    }

    func saveFloatingOrigin(_ point: CGPoint) {
        floatingOrigin = point
        d.set(Double(point.x), forKey: "floatingX")
        d.set(Double(point.y), forKey: "floatingY")
    }
    /// White slab behind the active word in Ransom Note style.
    @Published var ransomHighlight: Bool { didSet { d.set(ransomHighlight, forKey: "ransomHighlight") } }
    /// Words land one by one into a per-line collage instead of a stack.
    /// Layers on top of whichever display style is chosen.
    @Published var kineticMotion: Bool { didSet { d.set(kineticMotion, forKey: "kineticMotion") } }
    @Published var artworkColorSync: Bool { didSet { d.set(artworkColorSync, forKey: "artworkColorSync") } }
    @Published var fontChoice: FontChoice { didSet { d.set(fontChoice.rawValue, forKey: "fontChoice") } }
    @Published var fontSize: Double      { didSet { d.set(fontSize, forKey: "fontSize") } }
    @Published var offsetMs: Int         { didSet { d.set(offsetMs, forKey: "offsetMs") } }
    /// Display IDs the overlay must not appear on.
    @Published var disabledDisplays: Set<UInt32> {
        didSet { d.set(Array(disabledDisplays).map(Int.init), forKey: "disabledDisplays") }
    }

    // Maestro's own colours: white words on blue, pink behind them.
    static let defaultLyric = "#FFB3E2"
    static let defaultHighlight = "#0038FF"
    static let defaultSecondary = "#B79CFF"

    /// Font for the floating window: same face, capped so three stacked rows
    /// fit inside the small panel instead of being clipped.
    var compactFontSize: Double { min(fontSize, 26) }

    func resetColors() {
        lyricColor = Self.defaultLyric
        highlightColor = Self.defaultHighlight
        secondaryColor = Self.defaultSecondary
    }

    private init() {
        let store = UserDefaults.standard
        func bool(_ key: String, default def: Bool) -> Bool {
            store.object(forKey: key) == nil ? def : store.bool(forKey: key)
        }
        showWhenUnlocked = bool("showWhenUnlocked", default: true)
        keepScreenAwake  = bool("keepScreenAwake", default: false)
        displayStyle = DisplayStyle(rawValue: store.string(forKey: "displayStyle") ?? "") ?? .fisheyeVisual
        lyricColor     = store.string(forKey: "lyricColor") ?? Self.defaultLyric
        highlightColor = store.string(forKey: "highlightColor") ?? Self.defaultHighlight
        secondaryColor = store.string(forKey: "secondaryColor") ?? Self.defaultSecondary
        romanize         = bool("romanizeLyrics", default: true)
        // Default to no backdrop: the lock screen should look untouched unless
        // the user explicitly asks for it to be darkened.
        lockBackdrop = LockBackdrop(rawValue: store.string(forKey: "lockBackdropMode") ?? "")
                       ?? .off
        overlayMode = OverlayMode(rawValue: store.string(forKey: "overlayMode") ?? "") ?? .fullScreen
        if store.object(forKey: "floatingX") != nil, store.object(forKey: "floatingY") != nil {
            floatingOrigin = CGPoint(x: store.double(forKey: "floatingX"),
                                     y: store.double(forKey: "floatingY"))
        } else {
            floatingOrigin = nil
        }
        if store.object(forKey: "floatingW") != nil, store.object(forKey: "floatingH") != nil {
            let w = store.double(forKey: "floatingW"), h = store.double(forKey: "floatingH")
            floatingSize = (w >= 320 && h >= 150) ? CGSize(width: w, height: h) : nil
        } else {
            floatingSize = nil
        }
        ransomHighlight  = bool("ransomHighlight", default: true)
        kineticMotion    = bool("kineticMotion", default: false)
        artworkColorSync = bool("artworkColorSync", default: true)
        fontChoice = FontChoice(rawValue: store.string(forKey: "fontChoice") ?? "") ?? .sfRounded
        let size = store.double(forKey: "fontSize")
        fontSize = size > 0 ? size : 40
        offsetMs = store.integer(forKey: "offsetMs")
        let ids = (store.array(forKey: "disabledDisplays") as? [Int]) ?? []
        disabledDisplays = Set(ids.map(UInt32.init))
    }
}
