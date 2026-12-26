import SwiftUI
import XCTest
@testable import Maestro

final class LyricsTests: XCTestCase {
    // MARK: word-by-word (yrc)

    func testWordTimings() throws {
        let lyrics = try XCTUnwrap(LyricsParser.parseYRC("[1000,900](1000,300,0)late (1300,600,0)night"))
        XCTAssertTrue(lyrics.trueWordLevel)
        XCTAssertEqual(lyrics.lines[0].text, "late night")
        XCTAssertEqual(lyrics.lines[0].words.map(\.startMs), [1000, 1300])
        XCTAssertEqual(lyrics.lines[0].words.last?.endMs, 1900)
    }

    func testWordsInBracketsAreKept() throws {
        let lyrics = try XCTUnwrap(LyricsParser.parseYRC("[0,900](0,300,0)go (300,300,0)(oh) (600,300,0)home"))
        XCTAssertEqual(lyrics.lines[0].text, "go (oh) home")
        XCTAssertEqual(lyrics.lines[0].words.count, 3)
    }

    // MARK: line by line (lrc)

    func testAnEmptyTimestampEndsTheLineBefore() throws {
        let lyrics = try XCTUnwrap(LyricsParser.parseLRC("[00:10.00]one more line\n[00:12.50]\n[00:40.00]after the break"))
        XCTAssertEqual(lyrics.lines.map(\.text), ["one more line", "after the break"])
        XCTAssertEqual(lyrics.lines[0].endMs, 12_500)
    }

    func testFractionsAndRepeatedTimestamps() throws {
        let lyrics = try XCTUnwrap(LyricsParser.parseLRC("[00:01.5][00:02.25][00:03.125]again"))
        XCTAssertEqual(lyrics.lines.map(\.startMs), [1500, 2250, 3125])
    }

    func testOnlyRealCreditsAreDropped() {
        for credit in ["作曲 : 王", "鼓：李", "Produced by Someone", "Mixing Engineer: Someone"] {
            XCTAssertTrue(LyricsParser.isCreditLine(credit), credit)
        }
        for sung in ["你的鼓励", "we were produced by the night", "I am the composer of my days"] {
            XCTAssertFalse(LyricsParser.isCreditLine(sung), sung)
        }
    }

    func testTheLineBeingSung() throws {
        let lyrics = try XCTUnwrap(LyricsParser.parseLRC("[00:10.00]a\n[00:20.00]b"))
        XCTAssertNil(lyrics.lineIndex(atMs: 9_999))
        XCTAssertEqual(lyrics.lineIndex(atMs: 10_000), 0)
        XCTAssertEqual(lyrics.lineIndex(atMs: 90_000), 1)
    }

    // MARK: estimated word timings

    func testEstimatedWordsFillTheLineInOrder() {
        let lines = (0..<8).map { LyricLine(startMs: $0 * 3000, endMs: ($0 + 1) * 3000, text: "coffee before the morning", words: []) }
        let filled = WordInterpolator.interpolate(Lyrics(lines: lines, wordByWord: false))
        XCTAssertFalse(filled.trueWordLevel)
        let words = filled.lines[0].words
        XCTAssertEqual(words.map(\.text).joined(), "coffee before the morning")
        XCTAssertEqual(words.first?.startMs, 0)
        XCTAssertLessThanOrEqual(words.last!.endMs, 3000)
        for (a, b) in zip(words, words.dropFirst()) { XCTAssertLessThanOrEqual(a.startMs, b.startMs) }
    }

    func testPunctuationStaysWithItsWord() {
        let line = LyricLine(startMs: 0, endMs: 3000, text: "\"well,\" she said, \"come on\"", words: [])
        let words = WordInterpolator.interpolate(Lyrics(lines: [line], wordByWord: false)).lines[0].words.map(\.text)
        XCTAssertEqual(words, ["\"well,\" ", "she ", "said, ", "\"come ", "on\""])
    }

    func testPaperLettersLeaveOutPunctuation() {
        XCTAssertEqual(RansomText.cuttable("SAID,"), "SAID")
        XCTAssertEqual(RansomText.cuttable("\"COME"), "COME")
        XCTAssertEqual(RansomText.cuttable("DON'T"), "DON'T")
        XCTAssertEqual(RansomText.cuttable("WHY?"), "WHY?")
        XCTAssertEqual(RansomText.cuttable("..."), "...")
    }

    func testTheSungWordCanBeReadOnItsStrip() {
        for pale in ["#FFFFFF", "#F6ECD9", "#BFDBFF", "#F2C230"] { XCTAssertEqual(Color(hex: pale).ink, .black, pale) }
        for deep in ["#E03C1F", "#1B1A17", "#D2276F", "#0038FF"] { XCTAssertEqual(Color(hex: deep).ink, .white, deep) }
    }

    // MARK: finding the right song

    func testTitlesAreCleanedForSearching() {
        XCTAssertEqual(LyricsProvider.cleanedTitle("Midnight (feat. Someone) - Remastered 2011"), "Midnight")
        XCTAssertEqual(LyricsProvider.primaryArtist("First, Second & Third"), "First")
        XCTAssertEqual(LyricsProvider.normalize("São Paulo!"), "saopaulo")
    }

    func testOtherRecordingsAreRefused() {
        XCTAssertTrue(LyricsProvider.isOtherRendition("Midnight (Karaoke)", wanted: "Midnight"))
        XCTAssertFalse(LyricsProvider.isOtherRendition("Midnight (Live)", wanted: "Midnight - Live"))
        XCTAssertFalse(LyricsProvider.isOtherRendition("Midnight", wanted: "Midnight"))
    }

    // MARK: other scripts

    func testRomanizingKeepsTheTimings() {
        let line = LyricLine(startMs: 0, endMs: 500, text: "வணக்கம்", words: [LyricWord(text: "வணக்கம்", startMs: 0, endMs: 500)])
        let latin = Romanizer.romanize(Lyrics(lines: [line], wordByWord: true, trueWordLevel: true))
        XCTAssertTrue(latin.trueWordLevel)
        XCTAssertFalse(Romanizer.needsRomanization(latin.lines[0].text))
        XCTAssertEqual(latin.lines[0].words[0].endMs, 500)
        XCTAssertEqual(Romanizer.toLatin("already fine"), "already fine")
    }
}

final class PlaybackClockTests: XCTestCase {
    private func sample(_ host: Double, _ position: Double, rtt: Double = 0.02) -> PlaybackClock.Sample {
        .init(host: host, position: position, rtt: rtt)
    }

    func testItRunsBetweenSamples() {
        var clock = PlaybackClock()
        clock.ingest(sample(100, 30), playing: true)
        XCTAssertEqual(clock.position(at: 102.5), 32.5, accuracy: 0.0001)
    }

    func testJitterDoesNotMakeItJump() {
        var clock = PlaybackClock(), last = 0.0
        for i in 0..<200 {
            let host = 100 + Double(i) * 0.4, slow = i % 3 == 0
            clock.ingest(sample(host, 10 + Double(i) * 0.4 + (slow ? 0.02 : 0), rtt: slow ? 0.06 : 0.015), playing: true)
            clock.advance(to: host)
            let now = clock.position(at: host)
            if i > 0 { XCTAssertEqual(now - last, 0.4, accuracy: 0.03) }
            last = now
        }
    }

    func testASeekIsFollowedAtOnce() {
        var clock = PlaybackClock()
        clock.ingest(sample(100, 30), playing: true)
        clock.ingest(sample(100.4, 95), playing: true)
        XCTAssertEqual(clock.position(at: 100.4), 95, accuracy: 0.001)
        clock.ingest(sample(101, 95.6), playing: false)
        XCTAssertEqual(clock.position(at: 160), 95.6, accuracy: 0.001)
    }
}
