import SwiftUI

/// The floating window: a compact now-playing widget - album art, track info,
/// a scrubbable progress bar, transport controls, and the current lyric line.
struct FloatingPlayerView: View {
    @ObservedObject var engine: SyncEngine
    @ObservedObject var settings: AppSettings
    @ObservedObject private var artworkSync = ArtworkColorSync.shared

    @State private var scrubbing: Double?

    private var np: NowPlaying { engine.nowPlaying }
    private var palette: LyricPalette { settings.palette(artwork: artworkSync) }
    private var accent: Color { palette.highlight }

    private var progress: Double {
        if let scrubbing { return scrubbing }
        guard np.durationSec > 0 else { return 0 }
        return min(max(engine.estimatedPositionSec / np.durationSec, 0), 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            scrubber
            Divider().opacity(0.18)
            lyricLine        // expands to fill whatever height is left
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(16)
        .glassPanel(tint: accent, radius: 24)
    }

    // MARK: - Art + title + transport

    private var header: some View {
        HStack(spacing: 12) {
            artwork
            VStack(alignment: .leading, spacing: 2) {
                Text(np.hasTrack ? np.title : "Nothing playing")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(np.artist)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            transport
        }
    }

    private var artwork: some View {
        Group {
            if let art = artworkSync.artwork {
                Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Rectangle().fill(accent.opacity(0.35))
                    Image(systemName: "music.note")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
        }
        .frame(width: 50, height: 50)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var transport: some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 8) {
                transportButton("backward.fill", size: 12) { PlaybackControl.previous(np.source) }
                transportButton(np.isPlaying ? "pause.fill" : "play.fill", size: 15) {
                    PlaybackControl.playPause(np.source)
                }
                transportButton("forward.fill", size: 12) { PlaybackControl.next(np.source) }
            }
        }
        .foregroundStyle(.white)
    }

    private func transportButton(_ symbol: String, size: CGFloat,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: size + 14, height: size + 14)
                .contentShape(Circle())
        }
        .glassControl(tint: accent)
        .disabled(!np.hasTrack)
        .opacity(np.hasTrack ? 1 : 0.35)
    }

    // MARK: - Scrubber

    /// Native Slider rather than a hand-drawn bar: it gets the system's own
    /// track, knob, hover and Liquid Glass treatment for free, and behaves the
    /// way every other macOS scrubber does.
    private var scrubber: some View {
        VStack(spacing: 2) {
            Slider(
                value: Binding(
                    get: { scrubbing ?? progress },
                    set: { scrubbing = $0 }
                ),
                in: 0...1,
                onEditingChanged: { editing in
                    guard !editing else { return }
                    if let v = scrubbing, np.durationSec > 0 {
                        PlaybackControl.seek(v * np.durationSec, in: np.source)
                    }
                    scrubbing = nil
                }
            )
            .controlSize(.small)
            .tint(accent)
            .disabled(!np.hasTrack || np.durationSec <= 0)

            HStack {
                Text(time(progress * np.durationSec))
                Spacer()
                Text(time(np.durationSec))
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
        }
    }

    private func time(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    // MARK: - Lyric line

    /// The lyric area uses the same renderer as the full-screen overlay, so
    /// Ransom Note and the other styles work here too. It grows with the
    /// window: type size is derived from the space available rather than fixed,
    /// and is capped by the user's chosen size.
    private var lyricLine: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let size = min(max(h * 0.30, 13), settings.fontSize)
            Group {
                if let line = currentLine, !line.words.isEmpty, settings.kineticMotion {
                    KineticCollage(words: line.words,
                                   currentMs: engine.currentMs,
                                   lineStartMs: line.startMs,
                                   lineEndMs: line.endMs,
                                   style: settings.displayStyle,
                                   palette: palette,
                                   seed: RansomLetters.seed(for: np.trackKey),
                                   whiteSlab: settings.ransomHighlight,
                                   fontSize: size,
                                   font: settings.font(at:),
                                   compact: true)
                        .id(line.startMs)
                } else if let line = currentLine, !line.words.isEmpty {
                    WordStack(words: line.words,
                              currentMs: engine.currentMs,
                              style: settings.displayStyle,
                              font: settings.font(at: size),
                              palette: palette,
                              seed: RansomLetters.seed(for: np.trackKey),
                              whiteSlab: settings.ransomHighlight,
                              fontSize: size,
                              radius: h > 220 ? 2 : 1)
                        .id(line.startMs)
                } else if let line = currentLine {
                    FilledLyricLine(text: line.text, fraction: lineFraction(line), accent: accent)
                        .id(line.startMs)
                } else {
                    Text(engine.lyrics == nil ? engine.status : " ")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                }
            }
            .frame(width: geo.size.width, height: h)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeOut(duration: 0.2), value: currentLine?.startMs)
    }

    private var currentLine: LyricLine? {
        guard let lyr = engine.lyrics, let i = engine.currentLineIndex,
              lyr.lines.indices.contains(i) else { return nil }
        return lyr.lines[i]
    }

    private func lineFraction(_ line: LyricLine) -> Double {
        let ms = engine.currentMs
        guard !line.words.isEmpty else {
            let span = Double(max(line.endMs - line.startMs, 1))
            return min(max(Double(ms - line.startMs) / span, 0), 1)
        }
        let total = line.words.reduce(0) { $0 + max($1.text.count, 1) }
        var done = 0.0
        for w in line.words {
            let len = Double(max(w.text.count, 1))
            if ms >= w.endMs { done += len }
            else if ms >= w.startMs {
                let span = Double(max(w.endMs - w.startMs, 1))
                done += len * min(max(Double(ms - w.startMs) / span, 0), 1)
                break
            } else { break }
        }
        return min(max(done / Double(total), 0), 1)
    }
}

/// The lyric line, dim, with a bright copy revealed left-to-right as it is sung.
private struct FilledLyricLine: View {
    let text: String
    let fraction: Double
    let accent: Color

    var body: some View {
        ZStack(alignment: .leading) {
            base.foregroundStyle(.white.opacity(0.32))
            base.foregroundStyle(.white)
                .mask(alignment: .leading) {
                    GeometryReader { geo in
                        Rectangle().frame(width: geo.size.width * fraction)
                    }
                }
        }
    }

    private var base: some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .truncationMode(.tail)
    }
}
