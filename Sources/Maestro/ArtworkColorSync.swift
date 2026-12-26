import AppKit
import Combine

/// Derives a highlight + secondary colour from the current track's album art,
/// so the overlay is tinted to match the artwork.
/// Spotify exposes an artwork URL; Music returns raw image data.
@MainActor
final class ArtworkColorSync: ObservableObject {
    static let shared = ArtworkColorSync()

    /// The album art itself, for the floating player.
    @Published private(set) var artwork: NSImage?
    @Published private(set) var highlight: Color2 = .defaultHighlight
    @Published private(set) var secondary: Color2 = .defaultSecondary

    private var lastTrackKey = ""
    private let scriptQueue = DispatchQueue(label: "maestro.artwork")

    /// Simple RGB container so the view layer stays AppKit-free.
    struct Color2: Equatable {
        var r: Double, g: Double, b: Double
        static let defaultHighlight = Color2(r: 1, g: 1, b: 1)
        static let defaultSecondary = Color2(r: 0.75, g: 0.86, b: 1.0)
        var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    }

    func update(for np: NowPlaying) {
        guard np.hasTrack, np.trackKey != lastTrackKey else { return }
        lastTrackKey = np.trackKey

        let source = np.source
        scriptQueue.async { [weak self] in
            guard let image = Self.fetchArtwork(source: source) else {
                Log.line("auto sync: no artwork for current track")
                Task { @MainActor in self?.artwork = nil }
                return
            }
            Task { @MainActor in self?.artwork = image }
            // The palette is only applied when Auto Sync is on; the artwork
            // itself is always kept, since the floating player displays it.
            guard AppSettings.shared.artworkColorSync,
                  let pair = Self.extractPalette(image) else { return }
            Task { @MainActor in
                self?.highlight = pair.0
                self?.secondary = pair.1
                Log.line(String(format: "auto sync: accent #%02X%02X%02X",
                                Int(pair.0.r * 255), Int(pair.0.g * 255), Int(pair.0.b * 255)))
            }
        }
    }

    // MARK: - Artwork retrieval

    nonisolated private static func fetchArtwork(source: NowPlaying.Source) -> NSImage? {
        switch source {
        case .spotify:
            guard let urlString = runScriptString(
                    "tell application \"Spotify\" to return artwork url of current track"),
                  let url = URL(string: urlString),
                  let data = try? Data(contentsOf: url) else { return nil }
            return NSImage(data: data)
        case .music:
            guard let data = runScriptData(
                """
                tell application "Music"
                    if (count of artworks of current track) > 0 then
                        return raw data of artwork 1 of current track
                    end if
                end tell
                """) else { return nil }
            return NSImage(data: data)
        case .none:
            return nil
        }
    }

    nonisolated private static func runScriptString(_ src: String) -> String? {
        var err: NSDictionary?
        guard let s = NSAppleScript(source: src) else { return nil }
        let out = s.executeAndReturnError(&err)
        return err == nil ? out.stringValue : nil
    }

    nonisolated private static func runScriptData(_ src: String) -> Data? {
        var err: NSDictionary?
        guard let s = NSAppleScript(source: src) else { return nil }
        let out = s.executeAndReturnError(&err)
        return err == nil ? out.data : nil
    }

    // MARK: - Palette extraction

    /// Downsamples the artwork and picks the most vivid colour as the highlight,
    /// plus a lighter companion for the gradient.
    nonisolated private static func extractPalette(_ image: NSImage) -> (Color2, Color2)? {
        let side = 32
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: side * 4, bitsPerPixel: 32)
        else { return nil }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()

        var best: (score: Double, r: Double, g: Double, b: Double) = (-1, 1, 1, 1)
        var sum = (r: 0.0, g: 0.0, b: 0.0, n: 0.0)

        for y in 0..<side {
            for x in 0..<side {
                guard let c = rep.colorAt(x: x, y: y) else { continue }
                let r = Double(c.redComponent), g = Double(c.greenComponent), b = Double(c.blueComponent)
                sum = (sum.r + r, sum.g + g, sum.b + b, sum.n + 1)
                let maxC = max(r, g, b), minC = min(r, g, b)
                let sat = maxC <= 0 ? 0 : (maxC - minC) / maxC
                // Favour vivid, reasonably bright pixels.
                let score = sat * 1.4 + maxC * 0.6 - (maxC < 0.18 ? 1 : 0)
                if score > best.score { best = (score, r, g, b) }
            }
        }
        guard sum.n > 0 else { return nil }

        // Lift the highlight so it stays legible on a dark backdrop.
        let hl = lift(Color2(r: best.r, g: best.g, b: best.b), minBrightness: 0.72)
        let sc = lift(Color2(r: (best.r + sum.r / sum.n) / 2,
                             g: (best.g + sum.g / sum.n) / 2,
                             b: (best.b + sum.b / sum.n) / 2), minBrightness: 0.85)
        return (hl, sc)
    }

    nonisolated private static func lift(_ c: Color2, minBrightness: Double) -> Color2 {
        let maxC = max(c.r, max(c.g, c.b))
        guard maxC > 0.001, maxC < minBrightness else { return c }
        let k = minBrightness / maxC
        return Color2(r: min(c.r * k, 1), g: min(c.g * k, 1), b: min(c.b * k, 1))
    }
}
