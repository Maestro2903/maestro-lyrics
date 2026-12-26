import Foundation

/// Converts non-Latin lyrics (Tamil, Hindi, Japanese, Korean, ...) into readable
/// Latin script, so you can sing along without reading the original script.
/// Lines already in Latin are returned untouched.
enum Romanizer {

    /// True if the text contains letters outside the Latin ranges.
    static func needsRomanization(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            // Beyond Latin Extended-B / IPA, and an actual letter.
            scalar.value > 0x024F && CharacterSet.letters.contains(scalar)
        }
    }

    /// Transliterate a single string to Latin, stripping accents for legibility.
    static func toLatin(_ text: String) -> String {
        guard needsRomanization(text) else { return text }
        let latin = text.applyingTransform(.toLatin, reverse: false) ?? text
        return latin.applyingTransform(.stripDiacritics, reverse: false) ?? latin
    }

    /// Whether a whole lyric document is worth romanizing at all.
    static func needsRomanization(_ lyrics: Lyrics) -> Bool {
        lyrics.lines.contains { needsRomanization($0.text) }
    }

    /// Romanize every line (and word, preserving karaoke timings).
    static func romanize(_ lyrics: Lyrics) -> Lyrics {
        let lines = lyrics.lines.map { line -> LyricLine in
            let words = line.words.map {
                LyricWord(text: toLatin($0.text), startMs: $0.startMs, endMs: $0.endMs)
            }
            let text = words.isEmpty ? toLatin(line.text)
                                     : words.map(\.text).joined().trimmingCharacters(in: .whitespaces)
            return LyricLine(startMs: line.startMs, endMs: line.endMs, text: text, words: words)
        }
        return Lyrics(lines: lines, wordByWord: lyrics.wordByWord, trueWordLevel: lyrics.trueWordLevel)
    }
}
