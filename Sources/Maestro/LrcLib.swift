import Foundation

/// LRCLIB (https://lrclib.net) - a free, no-auth synced-lyrics API.
/// Used as the primary source: it answers an exact artist/track/duration query
/// in a single fast request, and does not degrade under repeated use the way
/// the NetEase endpoint does.
enum LrcLib {

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 8
        cfg.httpAdditionalHeaders = [
            // LRCLIB asks clients to identify themselves.
            "User-Agent": "Maestro/1.0 (macOS lyrics overlay)"
        ]
        return URLSession(configuration: cfg)
    }()

    /// Exact lookup first, then a search fallback.
    static func fetch(for np: NowPlaying) async -> Lyrics? {
        if let hit = await exact(np) { return hit }
        return await search(np)
    }

    // MARK: - Exact match

    private static func exact(_ np: NowPlaying) async -> Lyrics? {
        var items = [
            URLQueryItem(name: "artist_name", value: np.artist),
            URLQueryItem(name: "track_name", value: np.title)
        ]
        if !np.album.isEmpty { items.append(URLQueryItem(name: "album_name", value: np.album)) }
        if np.durationSec > 0 {
            items.append(URLQueryItem(name: "duration", value: String(Int(np.durationSec.rounded()))))
        }
        guard var comps = URLComponents(string: "https://lrclib.net/api/get") else { return nil }
        comps.queryItems = items
        guard let url = comps.url, let obj = await getJSON(url) as? [String: Any] else { return nil }
        return parse(obj, label: "exact")
    }

    // MARK: - Search fallback

    private static func search(_ np: NowPlaying) async -> Lyrics? {
        guard var comps = URLComponents(string: "https://lrclib.net/api/search") else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "track_name", value: np.title),
            URLQueryItem(name: "artist_name", value: np.artist)
        ]
        guard let url = comps.url, let list = await getJSON(url) as? [[String: Any]], !list.isEmpty
        else { return nil }

        // Prefer a synced result whose duration is closest to the playing track.
        let target = np.durationSec
        let synced = list.filter { ($0["syncedLyrics"] as? String)?.isEmpty == false }
        let pool = synced.isEmpty ? list : synced
        let best = pool.min { a, b in
            let da = abs(((a["duration"] as? Double) ?? 0) - target)
            let db = abs(((b["duration"] as? Double) ?? 0) - target)
            return da < db
        }
        guard let best else { return nil }
        if target > 0, abs(((best["duration"] as? Double) ?? 0) - target) > 25 { return nil }
        return parse(best, label: "search")
    }

    // MARK: - Shared

    private static func parse(_ obj: [String: Any], label: String) -> Lyrics? {
        let name = (obj["trackName"] as? String) ?? "?"
        let artist = (obj["artistName"] as? String) ?? "?"
        guard let synced = obj["syncedLyrics"] as? String, !synced.isEmpty,
              let parsed = LyricsParser.parseLRC(synced), !parsed.lines.isEmpty
        else {
            Log.line("lrclib: \(label) hit for \"\(name)\" but no synced lyrics")
            return nil
        }
        let filled = WordInterpolator.interpolate(parsed)
        Log.line("lrclib: \(label) match \"\(name)\" - \(artist) (\(filled.lines.count) lines)")
        return filled
    }

    private static func getJSON(_ url: URL) async -> Any? {
        do {
            let (data, response) = try await session.data(from: url)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                // 404 is the normal "not in the library" answer; anything else
                // is worth seeing, since NetEase then fills in alone.
                if http.statusCode != 404 { Log.line("lrclib: HTTP \(http.statusCode) for \(url.path)") }
                return nil
            }
            return try JSONSerialization.jsonObject(with: data)
        } catch {
            Log.line("lrclib: request failed - \(error.localizedDescription)")
            return nil
        }
    }
}
