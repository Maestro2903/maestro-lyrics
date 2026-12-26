import Foundation

/// Turns the player's polled, jittery position reports into a smooth clock.
///
/// Model: while playing, position advances at exactly 1.0 with host time, so
/// every sample is one estimate of the constant `origin = position - host`.
/// Samples arrive through Apple Events whose round trip varies (measured
/// 12-57 ms for a position-only read) and the true sampling instant lies
/// somewhere inside that window. So, as NTP's clock filter does, the estimate
/// is taken from the samples with the shortest round trips - the median origin
/// of the best three in a window of eight - rather than from whichever sample
/// came last. The origin used for display then slews toward that estimate a
/// few ms per frame, so corrections are invisible; only a real discontinuity
/// (seek, track start, play/pause) snaps.
///
/// Host times are `ProcessInfo.systemUptime`: monotonic, unaffected by clock
/// changes, and what the reader stamps its samples with.
struct PlaybackClock {
    struct Sample {
        let host: TimeInterval
        let position: Double
        /// Round trip of the Apple Event that read `position`; the sample is
        /// good to about half of it.
        let rtt: TimeInterval
        var origin: Double { position - host }
    }

    private(set) var playing = false
    private var samples: [Sample] = []
    /// Filtered estimate of the origin.
    private var target: Double = 0
    /// Origin currently used for display, slewing toward `target`.
    private var shown: Double = 0
    private var pausedAt: Double = 0
    private var lastAdvance: TimeInterval?
    /// Set by `ingest` when it snapped, cleared by the caller after logging.
    private(set) var lastSnapReason: String?

    static let windowSize = 8
    /// Beyond this a sample is a seek or a new track: snap, do not slew.
    static let snapThreshold = 0.12
    /// Slack in the consistency test for the player's own position tick
    /// (Spotify's reported position advances in ~10-20 ms steps).
    static let tolerance = 0.015
    /// How fast the displayed origin may drift toward the estimate.
    static let slewRate = 0.15   // seconds of correction per second

    /// Fold in a fresh sample.
    mutating func ingest(_ s: Sample, playing nowPlaying: Bool) {
        lastSnapReason = nil
        guard nowPlaying else {
            if playing { lastSnapReason = "paused" }
            playing = false
            pausedAt = s.position
            samples.removeAll()
            return
        }
        let residual = s.position - (target + s.host)
        if !playing || samples.isEmpty || abs(residual) > Self.snapThreshold {
            lastSnapReason = !playing ? "play"
                : String(format: "jump %+.0f ms", residual * 1000)
            samples = [s]
            target = s.origin
            shown = target
            playing = true
            return
        }
        // The true origin lies within half a round trip of every honest
        // sample, so two samples whose intervals cannot overlap are not from
        // the same timeline: the player moved (a stall at track start, a
        // small skip). The older ones are dropped rather than left to win
        // the filter on their short round trips.
        let before = samples.count
        samples.removeAll { abs($0.origin - s.origin) > ($0.rtt + s.rtt) / 2 + Self.tolerance }
        if samples.isEmpty, before > 0 {
            lastSnapReason = String(format: "step %+.0f ms", residual * 1000)
        }
        samples.append(s)
        if samples.count > Self.windowSize { samples.removeFirst() }
        let best = samples.sorted { $0.rtt < $1.rtt }.prefix(3).map(\.origin).sorted()
        target = best[best.count / 2]
    }

    /// Move the displayed origin toward the estimate. Call once per frame.
    mutating func advance(to host: TimeInterval) {
        defer { lastAdvance = host }
        guard playing, let last = lastAdvance else { return }
        let step = Self.slewRate * max(host - last, 0)
        let delta = target - shown
        shown += max(-step, min(step, delta))
    }

    /// Track position at `host`.
    func position(at host: TimeInterval) -> Double {
        playing ? shown + host : pausedAt
    }

    /// Current filter state, for the log.
    var summary: String {
        let rtts = samples.map { $0.rtt * 1000 }
        return String(format: "%d samples, rtt %.0f-%.0f ms, correction %+.0f ms",
                      samples.count, rtts.min() ?? 0, rtts.max() ?? 0, (target - shown) * 1000)
    }
}
