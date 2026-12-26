import Foundation

/// Reads current-track state from Spotify and Apple Music via AppleScript.
///
/// AppleScript is used (rather than ScriptingBridge) because it works uniformly
/// against both apps, never launches a non-running app, and degrades cleanly.
/// The first read triggers the macOS Automation (TCC) permission prompt.
///
/// NOTE: `st` is a reserved token in AppleScript -- `set st to ...` fails to
/// compile with error -2741. Player state is bound to `pState` for that reason.
/// Fields are joined with the `tab` constant rather than a "\t" escape.
///
/// Timing: every property read is its own Apple Event. A single script that
/// reads state, position and four track fields takes 100-150 ms, and the
/// position inside it is sampled ~20 ms in - nowhere near the midpoint. So the
/// position is read *alone* (one event, measured 19-57 ms) and stamped with
/// the midpoint of that call on the monotonic clock; the metadata is fetched
/// by a second, untimed script.
enum NowPlayingReader {

    /// Returns the currently-playing track, preferring whichever app is actually
    /// playing; falls back to whichever has a paused track.
    static func read() -> NowPlaying {
        let spotify = readPlayer(.spotify)
        if spotify.isPlaying { return spotify }
        let music = readPlayer(.music)
        if music.isPlaying { return music }
        if spotify.hasTrack { return spotify }
        if music.hasTrack { return music }
        return NowPlaying()
    }

    private static func readPlayer(_ source: NowPlaying.Source) -> NowPlaying {
        let scripts = source == .spotify ? spotify : music
        let t0 = ProcessInfo.processInfo.systemUptime
        let posRaw = run(scripts.position)
        let t1 = ProcessInfo.processInfo.systemUptime
        guard let posRaw, let position = Double(posRaw.replacingOccurrences(of: ",", with: "."))
        else { return NowPlaying() }   // "notrunning" / "stopped" / error

        var np = parse(run(scripts.metadata), source: source)
        np.positionSec = position
        np.sampledAt = (t0 + t1) / 2
        np.sampleRtt = t1 - t0
        return np
    }

    // MARK: - Scripts (compiled once; only ever run from the engine's script queue)

    private struct Scripts {
        let position: NSAppleScript
        let metadata: NSAppleScript
    }

    // Spotify: position in seconds, duration in ms. Music: both in seconds.
    private static let spotify = Scripts(
        position: NSAppleScript(source: positionSource(app: "Spotify"))!,
        metadata: NSAppleScript(source: metadataSource(app: "Spotify", duration: "((duration of t) / 1000)"))!)
    private static let music = Scripts(
        position: NSAppleScript(source: positionSource(app: "Music"))!,
        metadata: NSAppleScript(source: metadataSource(app: "Music", duration: "(duration of t)"))!)

    private static func positionSource(app: String) -> String {
        """
        if application "\(app)" is running then
            tell application "\(app)"
                try
                    return (player position as text)
                on error
                    return "stopped"
                end try
            end tell
        else
            return "notrunning"
        end if
        """
    }

    private static func metadataSource(app: String, duration: String) -> String {
        """
        if application "\(app)" is running then
            tell application "\(app)"
                try
                    set pState to (player state as text)
                    set t to current track
                    return pState & tab & (name of t) & tab & (artist of t) & tab & (album of t) & tab & (\(duration) as text)
                on error
                    return "stopped"
                end try
            end tell
        else
            return "notrunning"
        end if
        """
    }

    // MARK: - Helpers

    private static func parse(_ raw: String?, source: NowPlaying.Source) -> NowPlaying {
        guard let raw, !raw.isEmpty else { return NowPlaying() }
        let fields = raw.components(separatedBy: "\t")
        guard fields.count == 5 else { return NowPlaying() } // "stopped"/"notrunning"
        var np = NowPlaying()
        np.source = source
        np.isPlaying = (fields[0].lowercased() == "playing")
        np.title = fields[1]
        np.artist = fields[2]
        np.album = fields[3]
        np.durationSec = Double(fields[4].replacingOccurrences(of: ",", with: ".")) ?? 0
        return np
    }

    private static func run(_ script: NSAppleScript) -> String? {
        var error: NSDictionary?
        let out = script.executeAndReturnError(&error)
        if let error {
            // -600 = app not running, -1743 = not authorized (TCC). Stay quiet; caller handles empties.
            let code = (error[NSAppleScript.errorNumber] as? Int) ?? 0
            if code == -1743 {
                Log.line("PERMISSION DENIED: enable Automation for Maestro in System Settings > Privacy > Automation")
            } else if code != -600 { // -600 = app just not running; ignore
                Log.line("AppleScript error \(code) talking to a player")
            }
            return nil
        }
        return out.stringValue
    }
}
