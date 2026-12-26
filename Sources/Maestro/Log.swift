import Foundation

/// Lightweight append-only logger to ~/Library/Logs/Maestro.log for diagnostics.
enum Log {
    private static let url: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs", isDirectory: true)
        return dir.appendingPathComponent("Maestro.log")
    }()
    private static let df: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"; return f
    }()
    private static let q = DispatchQueue(label: "maestro.log")

    static func line(_ msg: String) {
        let entry = "\(df.string(from: Date()))  \(msg)\n"
        q.async {
            if let data = entry.data(using: .utf8) {
                if let h = try? FileHandle(forWritingTo: url) {
                    h.seekToEndOfFile(); h.write(data); try? h.close()
                } else {
                    try? entry.write(to: url, atomically: true, encoding: .utf8)
                }
            }
        }
        FileHandle.standardError.write(Data(entry.utf8))
    }
}
