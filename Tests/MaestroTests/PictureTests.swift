import AppKit
import SwiftUI
import XCTest
@testable import Maestro

/// Records the README pictures from the app's own views, a folder of frames for each:
///   MAESTRO_PICTURES=pictures swift test --filter PictureTests
/// The words are made up, so nobody's lyrics are in the repository.
final class PictureTests: XCTestCase {
    private static let fps = 20.0

    private final class Playhead: ObservableObject { @Published var ms = 0 }

    /// One line on a flat colour, sung as the playhead moves.
    private struct Sleeve: View {
        @ObservedObject var playhead: Playhead
        let lines: [LyricLine], style: AppSettings.DisplayStyle, kinetic: Bool
        let paper: Color, palette: LyricPalette, fontSize: CGFloat, seed: UInt64

        var body: some View {
            let line = lines.last { $0.startMs <= playhead.ms } ?? lines[0]
            ZStack {
                paper
                if kinetic {
                    GeometryReader { geo in
                        KineticCollage(words: line.words, currentMs: playhead.ms, lineStartMs: line.startMs,
                                       lineEndMs: line.endMs, style: style, palette: palette, seed: seed,
                                       whiteSlab: true, fontSize: fontSize, font: AppSettings.shared.font(at:))
                            .frame(width: geo.size.width * 0.8, height: geo.size.height * 0.8)
                            .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    }
                    .id(line.startMs)
                } else {
                    WordStack(words: line.words, currentMs: playhead.ms, style: style,
                              font: AppSettings.shared.font(at: fontSize), palette: palette, seed: seed,
                              whiteSlab: true, fontSize: fontSize, radius: 2)
                }
            }
        }
    }

    /// "late:300 night:700" becomes words sung for that long.
    private func lines(_ texts: [String]) -> [LyricLine] {
        var at = 0
        return texts.map { text in
            let start = at
            let words = text.split(separator: " ").map { part -> LyricWord in
                let pair = part.split(separator: ":"), length = Int(pair[1])!
                defer { at += length }
                return LyricWord(text: pair[0] + " ", startMs: at, endMs: at + length)
            }
            return LyricLine(startMs: start, endMs: at, text: words.map(\.text).joined(), words: words)
        }
    }

    @MainActor private func record(_ name: String, _ size: CGSize, in out: String, _ texts: [String],
                                   _ style: AppSettings.DisplayStyle, kinetic: Bool = false, paper: String,
                                   _ colors: (String, String, String), fontSize: CGFloat, seed: UInt64) throws {
        let dir = URL(fileURLWithPath: out).appendingPathComponent(name)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let sung = lines(texts), playhead = Playhead()
        let view = Sleeve(playhead: playhead, lines: sung, style: style, kinetic: kinetic, paper: Color(hex: paper),
                          palette: (Color(hex: colors.0), Color(hex: colors.1), Color(hex: colors.2)), fontSize: fontSize, seed: seed)
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -9000, y: -9000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }

        let start = Date(), end = sung.last!.endMs + 500
        for frame in 0... {
            let ms = Int(Double(frame) * 1000 / Self.fps)
            if ms > end { break }
            RunLoop.main.run(until: start.addingTimeInterval(Double(ms) / 1000))
            playhead.ms = ms
            let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            bitmap.size = size
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: dir.appendingPathComponent(String(format: "%03d.png", frame)))
        }
    }

    @MainActor func testPictures() throws {
        guard let out = ProcessInfo.processInfo.environment["MAESTRO_PICTURES"] else { throw XCTSkip("only when pictures are asked for") }
        let wide = CGSize(width: 1280, height: 640), half = CGSize(width: 800, height: 560)
        try record("cover", wide, in: out, ["turn:350 it:250 up:350 louder:1100", "nobody:450 is:250 asleep:1200"], .ransom, kinetic: true,
                   paper: "#E4DAC6", ("#1B1A17", "#E03C1F", "#1B1A17"), fontSize: 80, seed: 11)
        try record("fisheye", half, in: out, ["city:350 lights:450 keep:350 me:250 awake:900"], .fisheye,
                   paper: "#1B1A17", ("#F6ECD9", "#E03C1F", "#F6ECD9"), fontSize: 104, seed: 7)
        try record("visual", half, in: out, ["dance:450 under:350 the:200 moon:600 tonight:900"], .visual,
                   paper: "#EFB92E", ("#1B1A17", "#1B1A17", "#1B1A17"), fontSize: 92, seed: 7)
        try record("ransom-note", half, in: out, ["we:300 never:500 ever:450 sleep:1000"], .ransom,
                   paper: "#1D4B3A", ("#F6ECD9", "#1B1A17", "#F6ECD9"), fontSize: 92, seed: 7)
        try record("kinetic", half, in: out, ["we:250 stayed:450 up:300 all:250 night:400 again:900"], .fisheye, kinetic: true,
                   paper: "#E03C1F", ("#F6ECD9", "#1B1A17", "#F2C230"), fontSize: 70, seed: 11)
    }
}
