import Foundation

/// Sends transport commands to whichever player is currently active.
/// Mirrors NowPlayingReader: AppleScript, never launching a stopped app.
enum PlaybackControl {

    static func playPause(_ source: NowPlaying.Source) { send("playpause", to: source) }
    static func next(_ source: NowPlaying.Source)      { send("next track", to: source) }
    static func previous(_ source: NowPlaying.Source) {
        // Spotify needs it twice to actually go back rather than restart the
        // current track once it is a few seconds in.
        if source == .spotify { send("previous track", to: source) }
        send("previous track", to: source)
    }

    /// Jump to a position, in seconds.
    static func seek(_ seconds: Double, in source: NowPlaying.Source) {
        send("set player position to \(max(0, seconds))", to: source)
    }

    private static func send(_ command: String, to source: NowPlaying.Source) {
        guard source != .none else { return }
        let app = source.rawValue
        let script = """
        if application "\(app)" is running then
            tell application "\(app)" to \(command)
        end if
        """
        DispatchQueue.global(qos: .userInitiated).async {
            var err: NSDictionary?
            NSAppleScript(source: script)?.executeAndReturnError(&err)
            if let err {
                let code = (err[NSAppleScript.errorNumber] as? Int) ?? 0
                Log.line("playback: '\(command)' failed (\(code))")
            }
        }
    }
}
