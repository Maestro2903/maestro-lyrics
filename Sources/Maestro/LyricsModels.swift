import Foundation

/// A single timed word inside a lyric line (word-by-word / karaoke timing).
struct LyricWord: Equatable {
    let text: String
    let startMs: Int
    let endMs: Int
}

/// A single lyric line. `words` is empty for line-level (LRC) lyrics.
struct LyricLine: Equatable {
    let startMs: Int
    let endMs: Int
    let text: String
    let words: [LyricWord]

    var isWordByWord: Bool { !words.isEmpty }
}

/// A full parsed lyric document for one track.
struct Lyrics: Equatable {
    let lines: [LyricLine]
    let wordByWord: Bool
    /// True only when per-word timings came from the source (NetEase `yrc`),
    /// not from `WordInterpolator`. Real timings sync far better.
    var trueWordLevel: Bool = false

    /// Index of the line active at `ms`, or nil if before the first line.
    func lineIndex(atMs ms: Int) -> Int? {
        guard !lines.isEmpty else { return nil }
        if ms < lines[0].startMs { return nil }
        var lo = 0, hi = lines.count - 1, ans = 0
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].startMs <= ms { ans = mid; lo = mid + 1 }
            else { hi = mid - 1 }
        }
        return ans
    }
}

/// Snapshot of what a player is doing right now.
struct NowPlaying: Equatable {
    enum Source: String { case spotify = "Spotify", music = "Music", none = "None" }
    var source: Source = .none
    var title: String = ""
    var artist: String = ""
    var album: String = ""
    var durationSec: Double = 0
    var positionSec: Double = 0
    var isPlaying: Bool = false
    /// Host time (`ProcessInfo.systemUptime`) at which `positionSec` was read -
    /// the midpoint of the Apple Event that fetched it - and that event's round
    /// trip, which bounds the sample's error. The clock is anchored to these,
    /// never to "now" at the moment the snapshot is finally handled.
    var sampledAt: TimeInterval = 0
    var sampleRtt: TimeInterval = 0

    /// Stable identity of a track, used to decide when to re-fetch lyrics.
    var trackKey: String { "\(source.rawValue)|\(title)|\(artist)" }
    var hasTrack: Bool { source != .none && !title.isEmpty }
}
