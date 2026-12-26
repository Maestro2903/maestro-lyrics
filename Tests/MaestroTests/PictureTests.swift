import AppKit
import SwiftUI
import XCTest
@testable import Maestro

/// Draws the README pictures with the app's own views:
///   MAESTRO_PICTURES=docs/raw swift test --filter PictureTests
/// The words are made up for this, so nobody's lyrics are in the repository.
final class PictureTests: XCTestCase {
    private func line(_ words: [String], start: Int = 0, each: Int = 400) -> LyricLine {
        let timed = words.enumerated().map { i, w in
            LyricWord(text: w + " ", startMs: start + i * each, endMs: start + (i + 1) * each)
        }
        return LyricLine(startMs: start, endMs: start + words.count * each, text: words.joined(separator: " "), words: timed)
    }

    @MainActor private func draw<V: View>(_ name: String, _ size: CGSize, to dir: URL, _ view: V) throws {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).environment(\.colorScheme, .dark))
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -9000, y: -9000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(1.4)) // the words spring in
        // 3D and glass exist only once the window server has drawn them, so those need a real picture of the window.
        let file = dir.appendingPathComponent(name + ".png")
        if CGPreflightScreenCaptureAccess() {
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-o", "-l\(window.windowNumber)", file.path]
            try shot.run()
            shot.waitUntilExit()
            window.orderOut(nil)
            return
        }
        print("no screen recording permission: \(name) is drawn without its effects")
        let scale = 2.0
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: file)
        window.orderOut(nil)
    }

    @MainActor func testPictures() throws {
        guard let out = ProcessInfo.processInfo.environment["MAESTRO_PICTURES"] else { throw XCTSkip("only when pictures are asked for") }
        let dir = URL(fileURLWithPath: out)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let pink: LyricPalette = (Color(hex: "#FFB3E2"), Color(hex: "#0038FF"), Color(hex: "#B79CFF"))
        let settings = AppSettings.shared, song = line(["city", "lights", "keep", "me", "awake"])
        let size = CGSize(width: 900, height: 560)
        for (style, words, ms) in [(AppSettings.DisplayStyle.ship, song, 900), (.fisheye, song, 900), (.fisheyeVisual, line(["my", "heart", "is", "on", "fire"]), 500), (.visual, line(["dance", "under", "the", "moon", "tonight"]), 1300), (.ransom, line(["we", "never", "sleep"]), 500)] {
            try draw(style.rawValue.lowercased().replacingOccurrences(of: " ", with: "-"), size, to: dir,
                     WordStack(words: words.words, currentMs: ms, style: style, font: settings.font(at: 78), palette: pink, seed: 7, whiteSlab: true, fontSize: 78, radius: 2))
        }
        for (name, style, words) in [("kinetic", AppSettings.DisplayStyle.fisheye, ["we", "stayed", "up", "all", "night", "again"]), ("kinetic-ransom", .ransom, ["turn", "it", "up", "louder"])] {
            let l = line(words)
            // words may lean out of their area, so there is room around it
            try draw(name, CGSize(width: 1400, height: 1100), to: dir, KineticCollage(words: l.words, currentMs: l.endMs - 100, lineStartMs: l.startMs, lineEndMs: l.endMs, style: style, palette: pink, seed: 11, whiteSlab: true, fontSize: 62, font: settings.font(at:)).frame(width: 960, height: 720))
        }
        let engine = SyncEngine()
        engine.show(NowPlaying(source: .spotify, title: "City Lights", artist: "Maestro", album: "Late Nights", durationSec: 214, positionSec: 83, isPlaying: true), Lyrics(lines: [song], wordByWord: true), atMs: 900)
        try draw("floating", CGSize(width: 520, height: 250), to: dir, FloatingPlayerView(engine: engine, settings: settings).padding(6))
    }
}
