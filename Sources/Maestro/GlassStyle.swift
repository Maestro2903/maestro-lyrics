import SwiftUI

/// Liquid Glass wrappers with graceful fallback.
///
/// `glassEffect` and `buttonStyle(.glass)` arrived in macOS 26. The package
/// still targets macOS 14, so each use is availability-gated and falls back to
/// the pre-Tahoe material treatment rather than dropping support.
extension View {

    /// The main panel surface: glass, tinted by the album artwork.
    @ViewBuilder
    func glassPanel(tint: Color, radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular.tint(tint.opacity(0.22)), in: shape)
        } else {
            self.background(
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    LinearGradient(colors: [tint.opacity(0.30), tint.opacity(0.05)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Rectangle().fill(.black.opacity(0.26))
                }
            )
            .clipShape(shape)
        }
    }

    /// A concave glass control that reacts to hover and press.
    @ViewBuilder
    func glassControl(tint: Color) -> some View {
        if #available(macOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.plain)
        }
    }
}

/// Groups glass elements so they blend and morph together instead of each
/// sampling the backdrop independently.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder var content: Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}
