import SwiftUI

/// Renders text as ransom-note letter cutouts: each glyph is a photograph of a
/// real paper cutting, picked at random from the pile and given a small random
/// tilt, baseline bounce, scale jitter and gap - matching the reference
/// experiment's treatment (+/-8 deg, +/-0.06em dy, +/-12% scale, 0-0.2em gap).
struct RansomText: View {
    let text: String
    /// Cap height for a letter, in points.
    let height: CGFloat
    /// Seed so a given song keeps a stable pile, but songs differ.
    let seed: UInt64
    /// Fallback colour when a character has no cutout.
    let fallbackColor: Color

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            ForEach(Array(Self.cuttable(text).enumerated()), id: \.offset) { idx, ch in
                glyph(ch, index: idx)
            }
        }
    }

    /// Every cutting is as tall as a letter, so a comma or a quote mark would
    /// shout. They are left off the ends of a word; ? and ! are worth shouting.
    static func cuttable(_ word: String) -> String {
        let quiet = CharacterSet(charactersIn: ",.;:\"“”„«»")
        let bare = word.trimmingCharacters(in: quiet)
        return bare.isEmpty ? word : bare
    }

    @ViewBuilder
    private func glyph(_ ch: Character, index: Int) -> some View {
        if ch == " " {
            Color.clear.frame(width: height * 0.34, height: 1)
        } else if let variant = RansomLetters.shared.variant(for: ch, index: index, seed: seed),
                  let image = RansomLetters.shared.image(variant) {
            let r = jitter(index)
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: height * variant.aspect * r.scale, height: height * r.scale)
                .rotationEffect(.degrees(r.rotation))
                .offset(y: height * r.dy)
                .padding(.horizontal, height * r.gap * 0.5)
        } else {
            // No cutout for this character (e.g. non-Latin): draw it as text.
            Text(String(ch))
                .font(.system(size: height * 0.85, weight: .heavy, design: .rounded))
                .foregroundStyle(fallbackColor)
        }
    }

    /// Deterministic per-letter randomisation.
    private func jitter(_ index: Int) -> (rotation: Double, dy: Double, scale: Double, gap: Double) {
        let h = RansomLetters.hash(seed &+ UInt64(index &* 0x9E3779B1))
        func unit(_ shift: UInt64) -> Double { Double((h >> shift) & 0xFFFF) / 65535.0 }
        let rotation = (unit(0) * 2 - 1) * 8.0
        // A purely random 0-0.2em gap makes some letters collide and others
        // drift far apart. Use a firm base gap with light jitter, and give
        // more-tilted letters extra room since rotation overflows the layout
        // frame without widening it.
        let tiltRoom = abs(rotation) / 8.0 * 0.030
        return (rotation: rotation,
                dy:       (unit(16) * 2 - 1) * 0.05,       // +/- 0.05em bounce
                scale:    1.0 + (unit(32) * 2 - 1) * 0.10, // +/- 10%
                gap:      0.055 + unit(48) * 0.045 + tiltRoom)
    }
}
