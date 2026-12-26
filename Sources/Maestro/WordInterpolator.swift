import Foundation
import NaturalLanguage

/// When a track only has line-level (LRC) lyrics, playback still animates word
/// by word. This synthesises per-word timings by splitting each
/// line into words and distributing the line's duration across them, weighted
/// by word length (longer words are sung for longer).
///
/// Uses NLTokenizer so scripts without spaces (Japanese, Chinese, Thai) segment
/// correctly rather than becoming one giant "word".
enum WordInterpolator {

    static func interpolate(_ lyrics: Lyrics) -> Lyrics {
        guard !lyrics.wordByWord else { return lyrics }

        // Singing speed varies far more between songs than a single constant can
        // cover (measured medians run ~98-168 ms/char). So derive the rate from
        // this song's own lines, and cap each line against that. A fixed global
        // cap is simultaneously too tight for slow songs (words race ahead) and
        // too loose for fast ones (words stretch over instrumental gaps and lag).
        let pace = pacing(of: lyrics.lines)

        let lines = lyrics.lines.map { line -> LyricLine in
            let words = split(line.text)
            guard words.count > 1 else { return line }

            let chars = line.text.reduce(0) { $0 + ($1.isWhitespace ? 0 : 1) }
            let slot = max(line.endMs - line.startMs, 200)
            // The ceiling is this song's own upper-quartile pace, so ordinary
            // lines keep their full slot and only lines running past anything
            // the song actually does (i.e. containing a gap) get trimmed.
            // No tuned multiplier: the threshold comes from the song's data.
            let span = min(slot, max(600, Int(Double(chars) * pace.ceiling)))

            let weights = words.map { Double(max($0.count, 1)) }
            let total = weights.reduce(0, +)

            var timed: [LyricWord] = []
            var cursor = Double(line.startMs)
            for (word, weight) in zip(words, weights) {
                let dur = Double(span) * (weight / total)
                timed.append(LyricWord(text: word,
                                       startMs: Int(cursor),
                                       endMs: Int(cursor + dur)))
                cursor += dur
            }
            return LyricLine(startMs: line.startMs, endMs: line.endMs,
                             text: line.text, words: timed)
        }
        Log.line(String(format: "interpolation: pace %.0f ms/char (ceiling %.0f) from %d lines",
                        pace.typical, pace.ceiling, pace.sampleCount))
        return Lyrics(lines: lines, wordByWord: true, trueWordLevel: false)
    }

    /// Pace derived entirely from this song's own lines. `typical` is the
    /// median; `ceiling` is the upper quartile, i.e. the slowest pace the song
    /// genuinely sustains. Lines slower than the ceiling contain a gap rather
    /// than singing, so they are the only ones trimmed. Nothing here is tuned
    /// per language: whatever unit is used only has to be consistent within one
    /// song, and a measured comparison showed character counts are steadier
    /// across scripts (20% variation) than a syllable estimate (45%).
    private static func pacing(of lines: [LyricLine]) -> (typical: Double, ceiling: Double, sampleCount: Int) {
        var rates: [Double] = []
        for line in lines {
            let chars = line.text.reduce(0) { $0 + ($1.isWhitespace ? 0 : 1) }
            let slot = line.endMs - line.startMs
            guard chars > 2, slot > 300, slot < 20_000 else { continue }
            rates.append(Double(slot) / Double(chars))
        }
        guard rates.count >= 5 else { return (170, 230, rates.count) }
        rates.sort()
        func percentile(_ p: Double) -> Double {
            let idx = Int((Double(rates.count - 1) * p).rounded())
            return rates[min(max(idx, 0), rates.count - 1)]
        }
        return (percentile(0.50), percentile(0.75), rates.count)
    }

    /// Split a line into words, preserving the trailing space so re-joining the
    /// words reproduces the original line.
    private static func split(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        var pieces: [String] = []
        var last = text.startIndex

        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            // What sits between two words goes with the one it touches: in
            // `said, "come` the comma is said's and the quote is come's.
            var word = range.lowerBound
            if range.lowerBound > last {
                let gap = text[last..<range.lowerBound]
                if let space = gap.lastIndex(where: \.isWhitespace) { word = gap.index(after: space) }
                if pieces.isEmpty { word = text.startIndex }
                else { pieces[pieces.count - 1] += String(text[last..<word]) }
            }
            pieces.append(String(text[word..<range.upperBound]))
            last = range.upperBound
            return true
        }
        if last < text.endIndex, !pieces.isEmpty {
            pieces[pieces.count - 1] += String(text[last...])
        }
        return pieces.isEmpty ? [text] : pieces
    }
}
