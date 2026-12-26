import Foundation

/// Parses NetEase lyric formats into the app's `Lyrics` model.
enum LyricsParser {

    // MARK: - YRC (word-by-word)
    //
    // Each timed line looks like:
    //   [lineStartMs,lineDurMs](wStartMs,wDurMs,0)word(wStartMs,wDurMs,0)word ...
    // Metadata lines (song credits) are JSON objects starting with '{' — skipped.

    static func parseYRC(_ text: String) -> Lyrics? {
        var lines: [LyricLine] = []
        let lineHeader = try! NSRegularExpression(pattern: #"^\[(\d+),(\d+)\]"#)
        let wordToken = try! NSRegularExpression(pattern: #"\((\d+),(\d+),\d+\)((?:(?!\(\d+,\d+,\d+\)).)*)"#)

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = String(rawLine)
            if line.hasPrefix("{") { continue }
            let ns = line as NSString
            guard let h = lineHeader.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
                  let ls = Int(ns.substring(with: h.range(at: 1))),
                  let ld = Int(ns.substring(with: h.range(at: 2)))
            else { continue }

            var words: [LyricWord] = []
            var plain = ""
            let bodyRange = NSRange(location: h.range.length, length: ns.length - h.range.length)
            wordToken.enumerateMatches(in: line, range: bodyRange) { m, _, _ in
                guard let m,
                      let ws = Int(ns.substring(with: m.range(at: 1))),
                      let wd = Int(ns.substring(with: m.range(at: 2))) else { return }
                let word = ns.substring(with: m.range(at: 3))
                words.append(LyricWord(text: word, startMs: ws, endMs: ws + wd))
                plain += word
            }

            let trimmed = plain.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || isCreditLine(trimmed) { continue }
            lines.append(LyricLine(startMs: ls, endMs: ls + ld, text: trimmed, words: words))
        }

        guard !lines.isEmpty else { return nil }
        lines.sort { $0.startMs < $1.startMs }
        return Lyrics(lines: fillEndTimes(lines), wordByWord: true, trueWordLevel: true)
    }

    // MARK: - LRC (line-level)
    //
    // Lines look like: [mm:ss.xx]text  (a line may carry several timestamps).

    static func parseLRC(_ text: String) -> Lyrics? {
        var lines: [LyricLine] = []
        let stamp = try! NSRegularExpression(pattern: #"\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]"#)

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = String(rawLine)
            let ns = line as NSString
            let matches = stamp.matches(in: line, range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { continue }

            let lastStamp = matches.last!
            let contentStart = lastStamp.range.location + lastStamp.range.length
            let content = ns.substring(from: contentStart).trimmingCharacters(in: .whitespaces)
            if isCreditLine(content) { continue }

            for m in matches {
                let mm = Int(ns.substring(with: m.range(at: 1))) ?? 0
                let ss = Int(ns.substring(with: m.range(at: 2))) ?? 0
                var frac = 0
                if m.range(at: 3).location != NSNotFound {
                    let f = ns.substring(with: m.range(at: 3))
                    frac = Int(f) ?? 0
                    if f.count == 2 { frac *= 10 }        // centiseconds -> ms
                    else if f.count == 1 { frac *= 100 }
                }
                let startMs = (mm * 60 + ss) * 1000 + frac
                lines.append(LyricLine(startMs: startMs, endMs: startMs, text: content, words: []))
            }
        }

        lines.sort { $0.startMs < $1.startMs }
        // A timestamp with no words says when the line before it ends. It sets
        // that end and is not a line itself.
        let sung = fillEndTimes(lines).filter { !$0.text.isEmpty }
        return sung.isEmpty ? nil : Lyrics(lines: sung, wordByWord: false)
    }

    /// NetEase prepends production credits (often Chinese) as ordinary timed
    /// lines on some tracks. They are not lyrics -- drop them.
    static func isCreditLine(_ text: String) -> Bool {
        // A role is a credit only when a name follows it ("鼓 : 王"). On their own
        // these are everyday words: "鼓" is in "鼓励", which people do sing.
        let role = #"^[^:：]{0,12}(作词|作曲|编曲|制作|录音|混音|母带|吉他|贝斯|鼓|和声|出品|监制|统筹|企划)[^:：]{0,8}[:：]"#
        if text.range(of: role, options: .regularExpression) != nil { return true }
        let english = #"^\s*((produced|written|composed|arranged|mixed|mastered) by\b|(composer|lyricist|arranger|producer|mixing engineer|mastering( engineer)?)\s*[:：])"#
        return text.range(of: english, options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: - Shared

    /// For lines whose end time is unknown/zero, extend to the next line's start.
    private static func fillEndTimes(_ lines: [LyricLine]) -> [LyricLine] {
        var out = lines
        for i in out.indices {
            let nextStart = i + 1 < out.count ? out[i + 1].startMs : out[i].startMs + 4000
            if out[i].endMs <= out[i].startMs {
                out[i] = LyricLine(startMs: out[i].startMs, endMs: nextStart,
                                   text: out[i].text, words: out[i].words)
            }
        }
        return out
    }
}
