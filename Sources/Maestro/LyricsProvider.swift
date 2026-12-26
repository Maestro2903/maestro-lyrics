import Foundation

/// Fetches and parses lyrics from the NetEase Cloud Music public API.
/// Prefers word-by-word ("yrc") timing; falls back to line-level ("lrc").
actor LyricsProvider {
    static let shared = LyricsProvider()

    private var cache: [String: Lyrics] = [:]
    private let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 10
        // The first response sets an `NMTID` cookie, and every search that sends
        // it back returns ten unrelated hot songs instead of results. Never
        // store or send cookies and the endpoint stays good indefinitely.
        cfg.httpCookieAcceptPolicy = .never
        cfg.httpShouldSetCookies = false
        cfg.httpCookieStorage = nil
        cfg.httpAdditionalHeaders = [
            "Referer": "https://music.163.com",
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Maestro/1.0"
        ]
        return URLSession(configuration: cfg)
    }()

    /// Returns lyrics for a track, using cache when possible.
    func lyrics(for np: NowPlaying) async -> Lyrics? {
        let key = np.trackKey
        if let hit = cache[key] { return hit }

        // Both sources are queried at once. NetEase can return true per-word
        // (`yrc`) timings, which sync far better than anything synthesised from
        // line-level data; LRCLIB is the reliable baseline. Running them
        // concurrently means preferring the better one costs no extra time.
        async let lrcLibTask = LrcLib.fetch(for: np)
        async let neteaseTask = neteaseLyrics(for: np)
        let ncm = await neteaseTask
        let lrc = await lrcLibTask

        let chosen: Lyrics?
        if let ncm, ncm.trueWordLevel {
            Log.line("sync: using ncm true word-level timings")
            chosen = ncm
        } else if let lrc {
            Log.line("sync: using lrclib line-level + interpolated words")
            chosen = lrc
        } else {
            chosen = ncm
        }
        if let chosen { cache[key] = chosen }
        return chosen
    }

    /// NetEase lookup, title-validated so its junk results are never used.
    private func neteaseLyrics(for np: NowPlaying) async -> Lyrics? {
        guard let songID = await searchSongID(title: np.title, artist: np.artist,
                                               durationSec: np.durationSec) else { return nil }
        return await fetchLyrics(songID: songID)
    }

    // MARK: - Search
    //
    // NetEase's search is easily derailed by Spotify/Music title decorations:
    // "São Paulo (feat. Anitta)" returns unrelated tracks, while "São Paulo"
    // matches instantly. So the title is cleaned first, and every candidate is
    // then validated on title *and* duration -- showing a different song's
    // lyrics is worse than showing none.

    private func searchSongID(title: String, artist: String, durationSec: Double) async -> Int? {
        let cleanTitle = Self.cleanedTitle(title)
        let mainArtist = Self.primaryArtist(artist)

        // Try the most specific query first, then progressively looser ones.
        let queries = [
            "\(cleanTitle) \(mainArtist)",
            cleanTitle,
            "\(title) \(artist)"        // last resort: the raw strings
        ]

        for q in queries {
            let candidates = await search(q)
            Log.line("search \"\(q)\" -> \(candidates.count) candidates" +
                     (candidates.isEmpty ? "" : "; top=\"\(candidates[0].name)\" dur=\(Int(candidates[0].durationMs))"))
            if let hit = Self.pick(from: candidates, title: cleanTitle, rawTitle: title, durationSec: durationSec) {
                Log.line("matched NetEase: \"\(hit.name)\" (id \(hit.id)) via query \"\(q)\"")
                return hit.id
            }
        }
        Log.line("NO acceptable match for \"\(cleanTitle)\" (artist=\"\(mainArtist)\", dur=\(Int(durationSec))s) - refusing to show another song's lyrics")
        return nil
    }

    private struct Candidate {
        let id: Int
        let name: String
        let durationMs: Double
    }

    private func search(_ query: String) async -> [Candidate] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        // `.urlQueryAllowed` leaves & + = alone, which would split "She & Him".
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?#"))
        guard !trimmed.isEmpty,
              let q = trimmed.addingPercentEncoding(withAllowedCharacters: allowed),
              let url = URL(string: "https://music.163.com/api/search/get?type=1&limit=10&offset=0&s=\(q)")
        else { return [] }

        guard let obj = await getJSON(url),
              let result = obj["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]]
        else { return [] }

        return songs.compactMap { s in
            guard let id = s["id"] as? Int, let name = s["name"] as? String else { return nil }
            return Candidate(id: id, name: name, durationMs: (s["duration"] as? Double) ?? 0)
        }
    }

    /// Accepts a candidate only if its title really matches and its length is close.
    ///
    /// Exact titles are trusted first. A candidate whose title merely *contains*
    /// ours ("All Around The World (La La La) Miku cover") is a different
    /// recording more often than not, so it needs a tight length agreement and
    /// must not be labelled as a cover, remix, live cut, etc.
    private static func pick(from candidates: [Candidate], title: String, rawTitle: String,
                             durationSec: Double) -> Candidate? {
        let want = normalize(title)
        guard !want.isEmpty else { return nil }
        let targetMs = durationSec * 1000

        // Other renditions are out regardless of how well the title matches.
        // Compared against the raw title: "Song - Live" may match "Song (Live)".
        let same = candidates.filter { c in
            if isOtherRendition(c.name, wanted: rawTitle) {
                Log.line("rejected \"\(c.name)\": other rendition of \"\(title)\"")
                return false
            }
            return true
        }
        // "Radhimaa (From "Think Indie")" is the same song as "Radhimaa": a
        // bracketed qualifier that is not a rendition marker counts as exact.
        let exact = same.filter { normalize(coreTitle($0.name)) == want }
        let loose = same.filter { c in
            let got = normalize(c.name)
            return normalize(coreTitle(c.name)) != want && (got.contains(want) || want.contains(got))
        }
        func closest(_ list: [Candidate]) -> Candidate? {
            list.min { abs($0.durationMs - targetMs) < abs($1.durationMs - targetMs) }
        }
        guard targetMs > 0 else { return exact.first ?? loose.first }

        // Prefer a close length (live cuts and edits won't line up).
        if let best = closest(exact), abs(best.durationMs - targetMs) <= 20_000 { return best }
        if let best = closest(loose), abs(best.durationMs - targetMs) <= 5_000 { return best }
        // Length disagrees. At a track switch the player can report the new
        // title with the previous track's duration, so an exact title match
        // is still trusted rather than blanking the song entirely.
        if let e = exact.first {
            Log.line("match on title only (duration disagreed): \"\(e.name)\"")
            return e
        }
        return nil
    }

    /// Labels that mark a different recording of the same title - its lyrics
    /// and timings will not line up with what is playing.
    private static let renditionPattern =
        #"\b(cover|remix|live|karaoke|instrumental|acoustic|nightcore|sped up|slowed|demo|version|ver|edit|mix)\b"#
    private static let renditionMarksCJK = ["翻唱", "伴奏", "现场", "混音", "钢琴版", "纯音乐"]

    static func isOtherRendition(_ name: String, wanted: String) -> Bool {
        let n = name.lowercased(), w = wanted.lowercased()
        if let r = n.range(of: renditionPattern, options: .regularExpression), !w.contains(n[r]) {
            return true
        }
        return renditionMarksCJK.contains { n.contains($0) && !w.contains($0) }
    }

    /// Title with every bracketed group and " - " suffix removed, for comparing.
    static func coreTitle(_ raw: String) -> String {
        var t = raw.replacingOccurrences(of: #"\s*[\(\[][^)\]]*[\)\]]"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s+-\s+.*$"#, with: "", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// Strips feature credits and version qualifiers that break NetEase search.
    static func cleanedTitle(_ raw: String) -> String {
        var t = raw
        // Remove "(feat. X)" / "(with X)" / "[feat. X]" groups.
        for pattern in [#"\s*[\(\[][^)\]]*\b(feat\.?|ft\.?|with)\b[^)\]]*[\)\]]"#] {
            t = t.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        // Remove trailing " - Remastered 2011", " - Single Version", etc.
        t = t.replacingOccurrences(of: #"\s+-\s+.*$"#, with: "", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// First credited artist only ("A, B & C" -> "A").
    static func primaryArtist(_ raw: String) -> String {
        let parts = raw.components(separatedBy: CharacterSet(charactersIn: ",&"))
        let first = parts.first ?? raw
        return first.replacingOccurrences(of: #"\b(feat\.?|ft\.?|with)\b.*$"#, with: "",
                                          options: [.regularExpression, .caseInsensitive])
                    .trimmingCharacters(in: .whitespaces)
    }

    /// Case/diacritic/punctuation-insensitive form for comparing titles.
    static func normalize(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    // MARK: - Fetch + choose format

    private func fetchLyrics(songID: Int) async -> Lyrics? {
        guard let url = URL(string: "https://music.163.com/api/song/lyric/v1?id=\(songID)&lv=1&yv=1&tv=1&cp=false")
        else { return nil }
        guard let obj = await getJSON(url) else { return nil }

        if let yrc = (obj["yrc"] as? [String: Any])?["lyric"] as? String,
           let parsed = LyricsParser.parseYRC(yrc), !parsed.lines.isEmpty {
            Log.line("lyrics: word-level via ncm (\(parsed.lines.count) lines)")
            return parsed
        }
        if let lrc = (obj["lrc"] as? [String: Any])?["lyric"] as? String,
           let parsed = LyricsParser.parseLRC(lrc), !parsed.lines.isEmpty {
            // No word timings from the source: synthesise them so playback still
            // animates word by word.
            let filled = WordInterpolator.interpolate(parsed)
            Log.line("lyrics: interpolated from line-level (\(filled.lines.count) lines)")
            return filled
        }
        Log.line("lyrics: nothing usable for song \(songID)")
        return nil
    }

    // MARK: - Networking

    private func getJSON(_ url: URL) async -> [String: Any]? {
        do {
            let (data, response) = try await session.data(from: url)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                Log.line("lyrics: HTTP \(http.statusCode) from ncm")
                return nil
            }
            let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            if let code = obj?["code"] as? Int, code != 200 {
                Log.line("lyrics: ncm returned code \(code)")
            }
            return obj
        } catch {
            Log.line("lyrics: request failed - \(error.localizedDescription)")
            return nil
        }
    }
}
