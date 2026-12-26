import SwiftUI

/// The overlay: the current line's words stacked vertically and centred, scaled
/// by a convex lens falloff, with the word being sung drawn in white on a solid
/// highlight slab.
struct OverlayRoot: View {
    @ObservedObject var engine: SyncEngine
    @ObservedObject var settings: AppSettings
    @ObservedObject private var artwork = ArtworkColorSync.shared
    @ObservedObject private var screen = ScreenState.shared
    /// Compact single-row layout for the floating window.
    var compact: Bool = false

    private var palette: LyricPalette { settings.palette(artwork: artwork) }

    private var line: LyricLine? {
        guard let lyr = engine.lyrics, let idx = engine.currentLineIndex,
              lyr.lines.indices.contains(idx) else { return nil }
        return lyr.lines[idx]
    }

    var body: some View {
        ZStack {
            // On the lock screen the wallpaper fights with the lyrics, so lay a
            // dark backdrop behind them. Only in full-screen mode - the floating
            // window has its own small background.
            if screen.locked && settings.lockBackdrop != .off && !compact {
                LockBackdropView(mode: settings.lockBackdrop)
                    .transition(.opacity)
            }
            if compact {
                content
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(.black.opacity(0.62))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(.white.opacity(0.12), lineWidth: 1))
                    )
                    .padding(8)
            } else {
                content
            }
        }
        .animation(.easeInOut(duration: 0.35), value: screen.locked)
    }

    /// Identity of the line on screen: the Kinetic collage is rebuilt per line
    /// so the old composition can animate out as a whole.
    private var lineKey: String? {
        guard let line else { return nil }
        return "\(engine.nowPlaying.trackKey)#\(line.startMs)"
    }

    @ViewBuilder
    private var content: some View {
        Group {
            if let line, !line.words.isEmpty, settings.kineticMotion {
                GeometryReader { geo in
                    KineticCollage(words: line.words,
                                   currentMs: engine.currentMs,
                                   lineStartMs: line.startMs,
                                   lineEndMs: line.endMs,
                                   style: settings.displayStyle,
                                   palette: palette,
                                   seed: RansomLetters.seed(for: engine.nowPlaying.trackKey),
                                   whiteSlab: settings.ransomHighlight,
                                   fontSize: compact ? settings.compactFontSize : settings.fontSize,
                                   font: settings.font(at:),
                                   compact: compact)
                        // Keep the collage in the middle of the screen, clear of
                        // the lock screen's clock and password field.
                        .frame(width: compact ? geo.size.width : min(geo.size.width * 0.74, 1400),
                               height: compact ? geo.size.height : geo.size.height * 0.62)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
                .id(lineKey)
                .transition(.asymmetric(insertion: .identity,
                                        removal: .opacity.combined(with: .scale(scale: 0.9))))
            } else if let line, !line.words.isEmpty {
                WordStack(words: line.words,
                          currentMs: engine.currentMs,
                          style: settings.displayStyle,
                          font: compact ? settings.compactFont : settings.resolvedFont,
                          palette: palette,
                          seed: RansomLetters.seed(for: engine.nowPlaying.trackKey),
                          whiteSlab: settings.ransomHighlight,
                          fontSize: compact ? settings.compactFontSize : settings.fontSize,
                          radius: compact ? 1 : 2)
            } else if let line {
                Text(line.text.lowercased())
                    .font(compact ? .system(size: 22, weight: .heavy, design: .rounded)
                                  : settings.resolvedFont)
                    .foregroundStyle(palette.lyric)
                    .lineLimit(2).minimumScaleFactor(0.5)
            } else {
                Color.clear.frame(height: 1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
        // Only Kinetic Motion swaps views per line; the stacks update in place.
        .animation(.easeIn(duration: 0.12), value: settings.kineticMotion ? lineKey : nil)
    }
}

/// Vertical stack of timed words centred on the one currently being sung.
/// Darkens the lock screen behind the lyrics.
///
/// This panel sits above the whole lock screen (SkyLight absolute level 400 vs
/// the lock UI's 300), so a solid fill also covers the clock and password
/// field. The default mode therefore leaves transparent gaps over the two
/// regions macOS draws its login controls in.
private struct LockBackdropView: View {
    let mode: AppSettings.LockBackdrop

    var body: some View {
        Group {
            switch mode {
            case .off:
                Color.clear
            case .full:
                Color.black.opacity(0.95)
            case .lyricsOnly:
                LinearGradient(stops: [
                    .init(color: .clear, location: 0.00),
                    .init(color: .clear, location: 0.55),
                    .init(color: .black.opacity(0.55), location: 0.72),
                    .init(color: .black.opacity(0.85), location: 1.00)
                ], startPoint: .top, endPoint: .bottom)
            case .keepLoginVisible:
                // Dark overall, fading to clear across the clock band (~11-25%)
                // and the avatar/password band (~44-64%).
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.93), location: 0.00),
                    .init(color: .black.opacity(0.93), location: 0.05),
                    .init(color: .clear,               location: 0.11),
                    .init(color: .clear,               location: 0.25),
                    .init(color: .black.opacity(0.93), location: 0.32),
                    .init(color: .black.opacity(0.93), location: 0.37),
                    .init(color: .clear,               location: 0.44),
                    .init(color: .clear,               location: 0.64),
                    .init(color: .black.opacity(0.93), location: 0.71),
                    .init(color: .black.opacity(0.95), location: 1.00)
                ], startPoint: .top, endPoint: .bottom)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

struct WordStack: View {
    let words: [LyricWord]
    let currentMs: Int
    let style: AppSettings.DisplayStyle
    let font: Font
    let palette: LyricPalette
    /// Stable per-song seed for cutout selection.
    let seed: UInt64
    /// Whether cutouts get the white slab behind the active word.
    let whiteSlab: Bool
    /// Letter height for cutouts, derived from the chosen font size.
    var cutoutHeight: CGFloat { fontSize * 1.15 }
    let fontSize: CGFloat

    /// How many words to show either side of the active one.
    let radius: Int

    private var activeIndex: Int {
        if let i = words.firstIndex(where: { currentMs >= $0.startMs && currentMs < $0.endMs } ) {
            return i
        }
        if let last = words.last, currentMs >= last.endMs { return words.count - 1 }
        return 0
    }

    var body: some View {
        let active = activeIndex
        let lower = max(0, active - radius)
        let upper = min(words.count - 1, active + radius)

        VStack(spacing: 2) {
            ForEach(lower...upper, id: \.self) { idx in
                let offset = idx - active
                wordView(words[idx], offset: offset, isActive: offset == 0)
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.78), value: active)
    }

    @ViewBuilder
    private func wordView(_ word: LyricWord, offset: Int, isActive: Bool) -> some View {
        let raw = word.text.trimmingCharacters(in: .whitespaces)
        let text = style.usesCutouts ? raw.uppercased() : raw.lowercased()
        let content = HStack(spacing: 10) {
            if style.usesCutouts {
                RansomText(text: text, height: cutoutHeight, seed: seed,
                           fallbackColor: isActive ? .black : palette.lyric)
            } else {
                Text(text)
            }
            if style.usesSymbols, let sym = WordSymbols.symbol(for: text) {
                Image(systemName: sym)
            }
        }
        .font(font)
        .lineLimit(1)
        .fixedSize()

        content
            // Cutouts are photographs, not glyphs: no outer tint. RansomText sets
            // its own colour for characters that have no cutout.
            .foregroundStyle(style.usesCutouts ? Color.primary
                                               : (isActive ? palette.highlight.ink : color(for: offset)))
            .padding(.horizontal, showSlab(isActive) ? (style.usesCutouts ? 10 : 14) : 0)
            .padding(.vertical, showSlab(isActive) ? (style.usesCutouts ? 6 : 2) : 0)
            .background {
                if showSlab(isActive) {
                    if style.usesCutouts {
                        // A clean, square white strip: paper cuttings are already
                        // irregular, so a sheared slab behind them reads as a
                        // skewed box rather than a highlight.
                        Color.white
                    } else {
                        palette.highlight
                            .transformEffect(CGAffineTransform(a: 1, b: 0, c: -0.09, d: 1, tx: 0, ty: 0))
                    }
                }
            }
            .scaleEffect(scale(offset) * ((isActive && style.usesCutouts) ? 1.18 : 1.0), anchor: .center)
            .rotationEffect(.degrees(tilt(offset)))
            .rotation3DEffect(.degrees(style == .ship ? Double(offset) * 9 : 0),
                              axis: (x: 1, y: 0, z: 0), perspective: 0.55)
            .opacity(opacity(offset))

    }

    /// The slab is always drawn for text styles; for cutouts it is optional.
    private func showSlab(_ isActive: Bool) -> Bool {
        isActive && (!style.usesCutouts || whiteSlab)
    }

    /// Convex lens: the centre word is largest, falling away quadratically.
    private func scale(_ offset: Int) -> Double {
        let o = Double(offset)
        if style.usesLens { return 1.0 / (1.0 + 0.52 * o * o) }
        return max(1.0 - 0.16 * abs(o), 0.55)
    }

    private func opacity(_ offset: Int) -> Double {
        switch abs(offset) {
        case 0: return 1.0
        case 1: return 0.9
        default: return 0.5
        }
    }

    private func color(for offset: Int) -> Color {
        abs(offset) == 1 ? palette.lyric : palette.secondary
    }

    /// Small deterministic tilt so the stack drifts rather than sitting square.
    private func tilt(_ offset: Int) -> Double {
        offset == 0 ? -1.5 : (offset % 2 == 0 ? 1.8 : -2.2)
    }
}

typealias LyricPalette = (lyric: Color, highlight: Color, secondary: Color)

extension AppSettings {
    /// Auto Sync takes the colours from the album art; otherwise the chosen ones.
    @MainActor func palette(artwork: ArtworkColorSync) -> LyricPalette {
        if artworkColorSync {
            return (Color(artwork.highlight.nsColor).opacity(0.95),
                    Color(artwork.highlight.nsColor),
                    Color(artwork.secondary.nsColor))
        }
        return (Color(hex: lyricColor), Color(hex: highlightColor), Color(hex: secondaryColor))
    }

    var compactFont: Font { font(at: compactFontSize) }
    var resolvedFont: Font { font(at: fontSize) }

    func font(at size: Double) -> Font {
        switch fontChoice {
        case .sfRounded:     return .system(size: size, weight: .heavy, design: .rounded)
        case .sfPro:         return .system(size: size, weight: .heavy, design: .default)
        case .newYork:       return .system(size: size, weight: .heavy, design: .serif)
        case .avenirNext:    return .custom("AvenirNext-Heavy", size: size)
        case .helveticaNeue: return .custom("HelveticaNeue-Bold", size: size)
        }
    }
}

extension Color {
    /// Build a colour from "#RRGGBB".
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }
    /// Black or white, whichever can be read on this colour. Album art gives
    /// pale highlights too, and white words vanish on those.
    var ink: Color {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return .white }
        func linear(_ v: CGFloat) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let light = 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
        return light > 0.45 ? .black : .white
    }
    /// Hex string for an NSColor-backed value.
    static func hexString(_ c: NSColor) -> String {
        let r = c.usingColorSpace(.sRGB) ?? c
        return String(format: "#%02X%02X%02X",
                      Int(r.redComponent * 255), Int(r.greenComponent * 255), Int(r.blueComponent * 255))
    }
}
