import Foundation
import Combine

/// Central state: polls the player, interpolates playback position between polls,
/// fetches lyrics on track change, and publishes the current line + timeline for the UI.
@MainActor
final class SyncEngine: ObservableObject {
    @Published private(set) var nowPlaying = NowPlaying()
    @Published private(set) var lyrics: Lyrics?
    @Published private(set) var currentMs: Int = 0
    @Published private(set) var currentLineIndex: Int?
    @Published private(set) var status: String = "Waiting for a song…"

    /// User-tunable sync nudge (ms). Positive = show lyrics earlier.
    @Published var offsetMs: Int = 0

    /// Show non-Latin lyrics transliterated into Latin script.
    @Published var romanize: Bool = true { didSet { applyRomanizationChoice() } }

    /// True when the loaded track's lyrics are in a non-Latin script.
    private(set) var lyricsAreNonLatin = false
    private var originalLyrics: Lyrics?
    private var romanizedLyrics: Lyrics?

    #if DEBUG
    /// Puts a song on screen without a player, for the README pictures.
    func show(_ song: NowPlaying, _ words: Lyrics, atMs ms: Int) {
        nowPlaying = song
        lyrics = words
        currentMs = ms
        currentLineIndex = words.lineIndex(atMs: ms)
        clock.ingest(.init(host: ProcessInfo.processInfo.systemUptime, position: song.positionSec, rtt: 0.01), playing: false)
    }
    #endif

    /// Smooth track time from the polled samples.
    private var clock = PlaybackClock()
    private var clockLogAt: TimeInterval = 0

    private var pollTimer: Timer?
    private var tickTimer: Timer?
    private let scriptQueue = DispatchQueue(label: "maestro.applescript")
    private var fetchTask: Task<Void, Never>?
    private var fetchAttempt = 0
    private var lastTrackKey = ""
    private var lastReadSummary = ""

    func start() {
        Log.line("Maestro started; polling Spotify + Apple Music")
        _ = AudioOutputLatency.shared   // reads the device and logs it
        poll() // immediate first read (also triggers the automation prompt)
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    /// Hand tick duties to a display link; drop the coarse fallback timer.
    func useDisplayLinkTiming() {
        guard tickTimer != nil else { return }
        tickTimer?.invalidate()
        tickTimer = nil
        Log.line("timing: driven by display link (native refresh)")
    }

    /// Re-arm the fallback timer. Without this, losing the display link (e.g.
    /// the host view being torn down on a mode switch) stops the clock outright
    /// instead of degrading to a coarser frame rate.
    func useTimerTiming() {
        guard tickTimer == nil else { return }
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        Log.line("timing: fallback timer (no display link)")
    }

    func stop() {
        pollTimer?.invalidate(); tickTimer?.invalidate()
        pollTimer = nil; tickTimer = nil
    }

    /// Where the player's render is right now (the scrubber's notion of time).
    var estimatedPositionSec: Double {
        clock.position(at: ProcessInfo.processInfo.systemUptime)
    }

    // MARK: - Polling (background) + track-change handling

    private func poll() {
        scriptQueue.async { [weak self] in
            let np = NowPlayingReader.read()
            Task { @MainActor in self?.apply(np) }
        }
    }

    private func apply(_ np: NowPlaying) {
        // Feed the clock the sample as it was taken, not as it arrives here:
        // the metadata read and the hop to the main actor have passed since.
        if np.hasTrack {
            clock.ingest(PlaybackClock.Sample(host: np.sampledAt, position: np.positionSec, rtt: np.sampleRtt),
                         playing: np.isPlaying)
            if let why = clock.lastSnapReason {
                Log.line(String(format: "clock: snap (%@) at %.3f s, rtt %.0f ms", why, np.positionSec, np.sampleRtt * 1000))
            }
        } else {
            clock = PlaybackClock()
        }
        nowPlaying = np
        let summary = "read: source=\(np.source.rawValue) playing=\(np.isPlaying) title=\(np.title.isEmpty ? "<none>" : np.title)"
        if summary != lastReadSummary { lastReadSummary = summary; Log.line(summary) }

        if np.trackKey != lastTrackKey {
            lastTrackKey = np.trackKey
            lyrics = nil
            originalLyrics = nil
            romanizedLyrics = nil
            lyricsAreNonLatin = false
            currentLineIndex = nil
            if np.hasTrack {
                status = "Loading lyrics for “\(np.title)”…"
                ArtworkColorSync.shared.update(for: np)
                fetchAttempt = 0
                scheduleFetch(after: 0.8)
            } else {
                status = "Nothing playing"
            }
        }
    }

    /// Track metadata is briefly inconsistent right at a switch (the new title
    /// can arrive with the previous track's duration), so wait for it to settle
    /// and always fetch with the newest snapshot. Failures are retried, because
    /// otherwise a single bad moment leaves the song permanently blank.
    private func scheduleFetch(after delay: Double) {
        fetchTask?.cancel()
        let key = lastTrackKey
        fetchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            guard let self else { return }
            let current = await MainActor.run { self.nowPlaying }
            guard current.trackKey == key, current.hasTrack else { return }
            await self.fetchLyrics(for: current)
        }
    }

    private func fetchLyrics(for np: NowPlaying) async {
        do {
            let result = await LyricsProvider.shared.lyrics(for: np)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard self.nowPlaying.trackKey == np.trackKey else { return }
                if let result {
                    self.originalLyrics = result
                    self.lyricsAreNonLatin = Romanizer.needsRomanization(result)
                    self.romanizedLyrics = self.lyricsAreNonLatin ? Romanizer.romanize(result) : result
                    self.applyRomanizationChoice()
                    let script = self.lyricsAreNonLatin ? " [non-Latin -> romanized]" : ""
                    self.status = (result.wordByWord ? "Word-by-word lyrics" : "Line lyrics")
                        + (self.lyricsAreNonLatin ? " (romanized)" : "")
                    Log.line("lyrics OK (\(result.lines.count) lines, wordByWord=\(result.wordByWord))\(script) for \(np.title)")
                } else if self.fetchAttempt < 3 {
                    // Retry with fresh metadata; the first attempt may have run
                    // on a half-updated snapshot.
                    self.fetchAttempt += 1
                    let backoff = Double(self.fetchAttempt) * 1.8
                    Log.line("lyrics retry \(self.fetchAttempt)/3 for \(np.title) in \(backoff)s")
                    self.scheduleFetch(after: backoff)
                } else {
                    self.lyrics = nil
                    self.status = "No lyrics found for “\(np.title)”"
                    Log.line("NO lyrics found for \(np.title) - \(np.artist)")
                }
            }
        }
    }

    /// Swap the displayed lyrics between original script and romanized.
    private func applyRomanizationChoice() {
        guard originalLyrics != nil else { return }
        lyrics = (romanize && lyricsAreNonLatin) ? romanizedLyrics : originalLyrics
    }

    // MARK: - Tick (30fps): update current time + line

    /// Advance the highlight. Driven by the display link when one is available
    /// (native refresh - 8 ms on a 120 Hz panel), else the fallback timer.
    ///
    /// What the listener hears lags the player's render by the output device's
    /// latency, so that is taken off before the user's own nudge is applied.
    func tick() {
        let host = ProcessInfo.processInfo.systemUptime
        clock.advance(to: host)
        let heard = clock.position(at: host) - AudioOutputLatency.shared.seconds
        let ms = Int(heard * 1000) + offsetMs
        currentMs = ms
        currentLineIndex = lyrics?.lineIndex(atMs: ms)
        // Periodic health line, so drift and jitter are visible in the log.
        if clock.playing, host - clockLogAt > 30 {
            clockLogAt = host
            Log.line("clock: \(clock.summary); output latency \(Int(AudioOutputLatency.shared.seconds * 1000)) ms")
        }
    }
}
