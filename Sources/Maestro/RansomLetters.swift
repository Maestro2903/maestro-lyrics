import AppKit

/// Loads the ransom-note letter cutouts (photographs of real paper cuttings)
/// and picks a variant per character deterministically, so a given song always
/// renders with the same "pile" of cuttings but different songs differ.
final class RansomLetters {
    static let shared = RansomLetters()

    struct Variant {
        let file: String
        let width: Double
        let height: Double
        var aspect: Double { height > 0 ? width / height : 0.6 }
    }

    private var table: [Character: [Variant]] = [:]
    private var cache: [String: NSImage] = [:]
    private let root: URL?

    private init() {
        let bundled = Bundle.main.resourceURL?.appendingPathComponent("ransom", isDirectory: true)
        // `swift run` and the tests have no app bundle: use the folder fetch-assets.sh fills.
        let hasBundled = bundled.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        root = hasBundled ? bundled : URL(fileURLWithPath: "Resources/ransom", isDirectory: true)
        loadManifest()
    }

    var isAvailable: Bool { !table.isEmpty }

    private func loadManifest() {
        guard let root,
              let data = try? Data(contentsOf: root.appendingPathComponent("manifest.json")),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { Log.line("ransom: manifest not found"); return }

        for (key, value) in obj {
            guard let ch = key.uppercased().first,
                  let list = value as? [[String: Any]] else { continue }
            let variants = list.compactMap { entry -> Variant? in
                guard let file = entry["file"] as? String else { return nil }
                return Variant(file: file,
                               width: (entry["w"] as? Double) ?? 100,
                               height: (entry["h"] as? Double) ?? 220)
            }
            if !variants.isEmpty { table[ch] = variants }
        }
        Log.line("ransom: \(table.count) characters, \(table.values.reduce(0) { $0 + $1.count }) cutouts")
    }

    /// Deterministic variant for a character at a position, given a seed.
    func variant(for character: Character, index: Int, seed: UInt64) -> Variant? {
        let key = Character(character.uppercased())
        guard let variants = table[key], !variants.isEmpty else { return nil }
        let pick = Int(Self.hash(seed &+ UInt64(index &* 2654435761) &+ UInt64(key.unicodeScalars.first!.value))
                       % UInt64(variants.count))
        return variants[pick]
    }

    func image(_ variant: Variant) -> NSImage? {
        if let hit = cache[variant.file] { return hit }
        guard let root else { return nil }
        let url = root.appendingPathComponent("cutouts").appendingPathComponent(variant.file)
        guard let img = NSImage(contentsOf: url) else { return nil }
        cache[variant.file] = img
        return img
    }

    /// splitmix64 - cheap, well-distributed, and stable across runs.
    static func hash(_ input: UInt64) -> UInt64 {
        var z = input &+ 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    /// Stable seed for a track, so cutouts change from song to song.
    static func seed(for text: String) -> UInt64 {
        var h: UInt64 = 0xCBF29CE484222325
        for byte in text.utf8 { h = (h ^ UInt64(byte)) &* 0x100000001B3 }
        return h
    }
}
