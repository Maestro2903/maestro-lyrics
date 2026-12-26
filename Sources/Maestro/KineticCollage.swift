import SwiftUI

/// "Kinetic Motion": every word of the line lands in its own spot with its own
/// size, tilt and treatment, and the line builds up into a poster-like collage
/// the way motion-graphics lyric edits do. It layers on any display style -
/// text styles draw type (with symbols for the Visual styles), Ransom Note
/// draws paper cutouts. Placement is seeded from the track and the line, so a
/// song always lays out the same way.
///
/// All of a line's words are laid out up front (hidden) and each one is
/// revealed in place when its timestamp arrives. That keeps the composition
/// still while words appear instead of reflowing around each newcomer.
struct KineticCollage: View {
    let words: [LyricWord]
    let currentMs: Int
    let lineStartMs: Int
    let lineEndMs: Int
    let style: AppSettings.DisplayStyle
    let palette: (lyric: Color, highlight: Color, secondary: Color)
    /// Per-track seed; mixed with the line start so every line differs.
    let seed: UInt64
    /// Whether cutouts get the white slab while active (Ransom Note).
    let whiteSlab: Bool
    let fontSize: CGFloat
    let font: (Double) -> Font
    /// Tighter scale range, no rotated words: for the floating window.
    var compact: Bool = false

    /// A word starts its entrance this much before its timestamp, so the
    /// spring's visible landing - not its first invisible frame - coincides
    /// with the sung onset. Roughly the spring's rise time.
    static let entranceLeadMs = 100

    private var lineSeed: UInt64 {
        RansomLetters.hash(seed ^ (UInt64(max(lineStartMs, 0)) &* 0x9E3779B97F4A7C15))
    }

    /// Slow push-in across the line, so the collage is never quite static.
    private var lineProgress: Double {
        let span = Double(max(lineEndMs - lineStartMs, 1))
        return min(max(Double(currentMs - lineStartMs) / span, 0), 1)
    }

    var body: some View {
        GeometryReader { geo in
            let plan = KineticPlanner.plan(words: words, seed: lineSeed, fontSize: fontSize,
                                           width: geo.size.width, height: geo.size.height,
                                           compact: compact, cutouts: style.usesCutouts)
            CollageLayout(seed: lineSeed, fontSize: fontSize, stacked: plan.stacked,
                          maxPerRow: plan.maxPerRow, maxRowWidth: geo.size.width * plan.rowFraction) {
                ForEach(Array(plan.words.enumerated()), id: \.offset) { i, word in
                    KineticWord(plan: word,
                                style: style,
                                font: font(fontSize * word.scale),
                                em: fontSize * word.scale,
                                palette: palette,
                                // Per word, so repeated words draw different cuttings.
                                seed: RansomLetters.hash(seed &+ UInt64(i) &* 0x9E3779B97F4A7C15),
                                whiteSlab: whiteSlab,
                                shown: currentMs + Self.entranceLeadMs >= words[i].startMs,
                                // The last word stays lit until the next line arrives,
                                // as in the stacks, rather than the whole line dimming.
                                active: currentMs >= words[i].startMs
                                        && (currentMs < words[i].endMs || i == words.count - 1))
                        .layoutValue(key: CollageLayout.SlotKey.self, value: word.slot)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .scaleEffect(1 + 0.035 * lineProgress)
        }
    }
}

// MARK: - Planning

/// Decides, per word, how big, how tilted and how dressed it is, and how it
/// enters. Everything comes from the seed so the same line always looks the
/// same on every display and on every replay.
enum KineticPlanner {
    struct Plan {
        let words: [WordPlan]
        /// One word per row, left-aligned with staggered indents.
        let stacked: Bool
        /// Row packing limits, decided here so the fit estimate below and the
        /// layout agree on the rows.
        let maxPerRow: Int
        let rowFraction: CGFloat
    }

    struct WordPlan {
        let text: String
        /// Font multiplier; large for the line's "hero" words.
        let scale: CGFloat
        /// Resting rotation in degrees (about -90 for upright words).
        let tilt: Double
        let hero: Bool
        let look: Look
        let entrance: Entrance
        let rest: Rest
        let slot: CollageLayout.Slot
    }

    enum Look { case plain, slab, extruded }
    enum Entrance { case pop, slideLeft, slideRight, drop, rise, spin }
    /// Colour a word settles into once it has been sung.
    enum Rest { case lyric, secondary }

    static func plan(words: [LyricWord], seed: UInt64, fontSize: CGFloat,
                     width: CGFloat, height: CGFloat, compact: Bool, cutouts: Bool) -> Plan {
        let rng = SeededUnit(base: seed)
        let n = words.count
        let texts = words.map { $0.text.trimmingCharacters(in: .whitespaces) }
        // Short rows so a line reads as a composition rather than a sentence;
        // long lines get a little more per row so they stay legible.
        let long = n > 8
        let maxPerRow = compact ? 6 : (long ? 4 : 3) + Int(rng.unit(3) * 2)
        let rowFraction: CGFloat = compact ? 1 : (long ? 0.8 : 0.66)

        // Hero words - about a third of the line - biased to the longer words
        // and the last one, which is usually the one that lands.
        let scores = texts.enumerated().map { i, t in
            Double(t.count) + (i == n - 1 ? 2.5 : 0) + rng.unit(UInt64(i) * 7 + 1) * 3
        }
        let heroCount = min(3, max(1, Int((Double(n) / 3).rounded(.up))))
        let cutoff = scores.sorted(by: >)[heroCount - 1]
        let stacked = !compact && (2...4).contains(n) && rng.unit(2) < 0.8

        var plans: [WordPlan] = []
        var usedVertical = false
        for i in 0..<n {
            let u = { (salt: UInt64) in rng.unit(UInt64(i) * 131 + salt) }
            let hero = scores[i] >= cutoff
            let raw = texts[i]
            let text = hero ? raw.uppercased() : raw.lowercased()

            // Poster-sized: heroes run up to ~2.5x the chosen size, the rest
            // sit a little above it. The width cap below keeps them on screen.
            var scale: CGFloat = hero
                ? (compact ? 1.2 + 0.3 * u(3) : 1.75 + 0.75 * u(3))
                : (compact ? 0.8 + 0.2 * u(3) : 0.9 + 0.35 * u(3))
            // A word must never be wider than the box it is laid out in.
            // Cutouts are wider than type: ~0.85em per letter at 1.15em tall.
            let perChar: CGFloat = cutouts ? 0.85 : (hero ? 0.72 : 0.6)
            let estimate = CGFloat(max(text.count, 1)) * fontSize * perChar + fontSize * 0.5
            scale = min(scale, width * 0.94 / estimate)

            // One short upright word per line at most: more stops being a flourish.
            let vertical = !compact && !hero && !stacked && !usedVertical
                           && n >= 3 && raw.count <= 3 && u(4) < 0.18
            if vertical { usedVertical = true }
            let tilt: Double = vertical ? -90 + (u(5) - 0.5) * 6
                             : hero ? (u(5) - 0.5) * 8
                             : (u(5) - 0.5) * 14

            let l = u(6)
            var look: Look = hero ? (l < 0.3 ? .extruded : l < 0.5 ? .slab : .plain)
                                  : (l < 0.18 ? .slab : .plain)
            // Cutouts: the white slab is the active highlight and nothing else,
            // so the sung word is the only one carrying a background.
            if cutouts && look == .slab { look = .plain }
            let e = u(7)
            let entrance: Entrance = e < 0.35 ? .pop
                                   : e < 0.50 ? .slideLeft
                                   : e < 0.65 ? .slideRight
                                   : e < 0.80 ? .drop
                                   : e < 0.90 ? .rise
                                   : .spin
            let rest: Rest = u(8) < 0.3 ? .secondary : .lyric
            let slot = CollageLayout.Slot(tilt: tilt,
                                          gapEm: 0.25 + 0.3 * u(9),
                                          jitterY: (u(10) - 0.5) * 2,
                                          indent: stacked ? u(11) * 0.16 : 0,
                                          extrudeEm: look == .extruded ? 0.15 : 0)
            plans.append(WordPlan(text: text, scale: scale, tilt: tilt, hero: hero, look: look,
                                  entrance: entrance, rest: rest, slot: slot))
        }

        // Fit: estimate the rows the layout will make and the height they need.
        // If the line would overflow its box, shrink every word by the same
        // factor - the layout never squeezes rows into each other.
        let fit = fitFactor(plans, stacked: stacked, maxPerRow: maxPerRow,
                            maxRowWidth: width * rowFraction, boxHeight: height,
                            fontSize: fontSize, cutouts: cutouts)
        if fit < 1 {
            plans = plans.map { w in
                WordPlan(text: w.text, scale: w.scale * fit, tilt: w.tilt, hero: w.hero, look: w.look,
                         entrance: w.entrance, rest: w.rest, slot: w.slot)
            }
        }
        return Plan(words: plans, stacked: stacked, maxPerRow: maxPerRow, rowFraction: rowFraction)
    }

    /// Rough size of a word as laid out (type or cutouts, padding, tilt).
    static func estimatedBox(_ w: WordPlan, fontSize: CGFloat, cutouts: Bool) -> CGSize {
        let em = fontSize * w.scale
        let perChar: CGFloat = cutouts ? 0.85 : (w.hero ? 0.72 : 0.6)
        let width = CGFloat(max(w.text.count, 1)) * em * perChar + em * 0.45
        let height = em * (cutouts ? 1.45 : 1.3)
        return CollageLayout.rotatedBounds(CGSize(width: width, height: height), degrees: w.tilt)
    }

    private static func fitFactor(_ plans: [WordPlan], stacked: Bool, maxPerRow: Int, maxRowWidth: CGFloat,
                                  boxHeight: CGFloat, fontSize: CGFloat, cutouts: Bool) -> CGFloat {
        guard boxHeight > 0 else { return 1 }
        let boxes = plans.map { estimatedBox($0, fontSize: fontSize, cutouts: cutouts) }
        let rows = CollageLayout.pack(boxes, gaps: plans.map { $0.slot.gapEm * fontSize },
                                      stacked: stacked, maxPerRow: maxPerRow, maxRowWidth: maxRowWidth)
        let rowGap = fontSize * CollageLayout.rowGapEm
        let total = rows.reduce(0) { $0 + ($1.map { boxes[$0].height }.max() ?? 0) } + rowGap * CGFloat(rows.count - 1)
        return total <= boxHeight ? 1 : max(0.35, boxHeight / total)
    }
}

/// Deterministic [0, 1) values from a seed and a salt.
struct SeededUnit {
    let base: UInt64
    func unit(_ salt: UInt64) -> Double {
        Double(RansomLetters.hash(base ^ (salt &* 0x9E3779B97F4A7C15)) >> 11) / Double(1 << 53)
    }
}

// MARK: - Layout

/// Packs the words into short rows (or one per row when `stacked`), alternates
/// row alignment for a zig-zag, and jitters each word within its row.
///
/// Nothing may overlap: every word is measured as the bounding box of its
/// *rotated* frame (plus room for the active-word bump, entrance overshoot
/// and extruded layers), rows are stacked at their full height, and a word's
/// vertical jitter is limited to the slack its row has around it. A line
/// taller than its box is shrunk by the planner beforehand; the layout itself
/// never squeezes rows together.
struct CollageLayout: Layout {
    struct Slot: Equatable {
        /// Resting rotation in degrees; the layout reserves the rotated bounds.
        var tilt: Double = 0
        /// Gap to the following word, in ems.
        var gapEm: CGFloat = 0.35
        /// Vertical nudge in [-1, 1], as a fraction of the row's slack.
        var jitterY: CGFloat = 0
        /// Stacked mode: row indent as a fraction of the width.
        var indent: CGFloat = 0
        /// Extra room, in ems, for extruded layers that hang below and right.
        var extrudeEm: CGFloat = 0
    }
    struct SlotKey: LayoutValueKey { static let defaultValue = Slot() }

    let seed: UInt64
    let fontSize: CGFloat
    let stacked: Bool
    let maxPerRow: Int
    let maxRowWidth: CGFloat

    static let rowGapEm: CGFloat = 0.12
    /// Room for the active-word scale bump (1.12) and spring overshoot.
    static let growth: CGFloat = 1.14

    /// Axis-aligned bounds of a `size` rectangle rotated by `degrees`.
    static func rotatedBounds(_ size: CGSize, degrees: Double) -> CGSize {
        let r = degrees * .pi / 180
        let c = abs(cos(r)), s = abs(sin(r))
        return CGSize(width: size.width * c + size.height * s,
                      height: size.width * s + size.height * c)
    }

    /// Greedy row packing over pre-measured boxes. Shared with the planner's
    /// fit estimate so both see the same rows.
    static func pack(_ boxes: [CGSize], gaps: [CGFloat], stacked: Bool,
                     maxPerRow: Int, maxRowWidth: CGFloat) -> [[Int]] {
        var rows: [[Int]] = []
        var current: [Int] = []
        var width: CGFloat = 0
        for i in boxes.indices {
            let gap = current.isEmpty ? 0 : gaps[i - 1]
            if !current.isEmpty && (stacked || current.count >= maxPerRow || width + gap + boxes[i].width > maxRowWidth) {
                rows.append(current); current = []; width = 0
            }
            width += (current.isEmpty ? 0 : gap) + boxes[i].width
            current.append(i)
        }
        rows.append(current)
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 800, height: 400))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let slots = subviews.map { $0[SlotKey.self] }
        // Reserve what the word will actually cover on screen, not its frame.
        let boxes = subviews.enumerated().map { i, sv -> CGSize in
            let s = sv.sizeThatFits(.unspecified)
            let extra = slots[i].extrudeEm * fontSize
            let grown = CGSize(width: s.width * Self.growth + extra, height: s.height * Self.growth + extra)
            return Self.rotatedBounds(grown, degrees: slots[i].tilt)
        }
        let gaps = slots.map { $0.gapEm * fontSize }
        let rows = Self.pack(boxes, gaps: gaps, stacked: stacked, maxPerRow: maxPerRow, maxRowWidth: maxRowWidth)

        let rowWidths: [CGFloat] = rows.map { row in
            row.enumerated().reduce(0) { acc, e in acc + boxes[e.element].width + (e.offset == 0 ? 0 : gaps[e.element - 1]) }
        }
        let rowHeights: [CGFloat] = rows.map { row in row.map { boxes[$0].height }.max() ?? 0 }
        // Rows at full height; the gap only shrinks when the line overflows,
        // which the planner's fit factor should already have prevented.
        let natural = rowHeights.reduce(0, +)
        let rowGap = rows.count > 1
            ? min(fontSize * Self.rowGapEm, max(0, (bounds.height - natural) / CGFloat(rows.count - 1)))
            : 0
        let total = natural + rowGap * CGFloat(rows.count - 1)

        let rng = SeededUnit(base: seed)
        let widest = rowWidths.max() ?? 0
        let flip = rng.unit(1) < 0.5
        var y = bounds.midY - total / 2

        for (r, row) in rows.enumerated() {
            var x: CGFloat
            if stacked {
                // Block centred on its widest row, each row nudged right by its indent.
                x = bounds.midX - widest / 2 + slots[row[0]].indent * bounds.width
            } else if rows.count == 1 {
                x = bounds.midX - rowWidths[r] / 2
            } else {
                let leading = (r % 2 == 0) != flip
                let slack = max(bounds.width - rowWidths[r], 0)
                let inset = slack * (0.04 + 0.10 * rng.unit(UInt64(r) + 10))
                x = leading ? bounds.minX + inset : bounds.maxX - inset - rowWidths[r]
            }
            x = max(bounds.minX, min(x, bounds.maxX - rowWidths[r]))
            let rowMidY = y + rowHeights[r] / 2
            for (k, i) in row.enumerated() {
                if k > 0 { x += gaps[i - 1] }
                let box = boxes[i]
                // Bounce only within the room this row has around the word.
                let slack = max(rowHeights[r] - box.height, 0) / 2
                let cy = rowMidY + slots[i].jitterY * slack
                subviews[i].place(at: CGPoint(x: x + box.width / 2, y: cy),
                                  anchor: .center, proposal: .unspecified)
                x += box.width
            }
            y += rowHeights[r] + rowGap
        }
    }
}

// MARK: - Word

/// One word of the collage. Sits hidden at its final position until `shown`,
/// then springs in along its planned entrance; while `active` it is lit, and
/// settles into its resting look once sung.
///
/// Text styles: white with a highlight glow while active, then the resting
/// colour. Ransom Note: the same treatment as the Ransom stack - the sung
/// word on its white slab (if enabled) at full strength, every other word
/// dimmed, no glow and no tint; the "extruded" look stacks grey paper layers
/// underneath.
private struct KineticWord: View {
    let plan: KineticPlanner.WordPlan
    let style: AppSettings.DisplayStyle
    let font: Font
    /// Effective font size, for em-relative padding and offsets.
    let em: CGFloat
    let palette: (lyric: Color, highlight: Color, secondary: Color)
    let seed: UInt64
    let whiteSlab: Bool
    let shown: Bool
    let active: Bool

    @State private var landed = false

    private var cutouts: Bool { style.usesCutouts }
    /// Text slab variants always carry their slab; for cutouts the slab is
    /// only ever the active highlight.
    private var showsSlab: Bool { cutouts ? (active && whiteSlab) : plan.look == .slab }
    /// Cutouts are photographs: they are dimmed when not being sung, the way
    /// the Ransom stack does it, rather than lit by a glow.
    private var restingOpacity: Double { cutouts ? 0.6 : 1 }

    var body: some View {
        ZStack {
            if plan.look == .extruded {
                // Stacked copies behind the word, like a printed drop-shadow -
                // or, for cutouts, more layers of paper underneath.
                ForEach((1...3).reversed(), id: \.self) { k in
                    label(color: palette.secondary)
                        .saturation(cutouts ? 0 : 1)
                        .brightness(cutouts ? -0.35 : 0)
                        .opacity(0.9 - Double(k) * 0.2)
                        .offset(x: CGFloat(k) * em * 0.05, y: CGFloat(k) * em * 0.05)
                }
            }
            label(color: textColor)
        }
        .padding(.horizontal, em * (cutouts ? 0.16 : 0.2))
        .padding(.vertical, em * (cutouts ? 0.1 : 0.03))
        .background {
            if showsSlab {
                if cutouts {
                    // Paper on paper: a clean white strip, never a sheared box.
                    Color.white
                } else {
                    palette.highlight
                        .transformEffect(CGAffineTransform(a: 1, b: 0, c: -0.09, d: 1, tx: 0, ty: 0))
                }
            }
        }
        .shadow(color: cutouts ? .clear : palette.highlight.opacity(active ? 0.85 : 0),
                radius: (active && !cutouts) ? em * 0.3 : 0)
        .opacity(active ? 1 : restingOpacity)
        .scaleEffect(active ? (cutouts ? 1.12 : 1.07) : 1)
        .rotationEffect(.degrees(plan.tilt))
        .animation(.spring(response: 0.22, dampingFraction: 0.72), value: active)
        .modifier(EntranceEffect(kind: plan.entrance, landed: landed, em: em))
        .onChange(of: shown, initial: true) { _, now in
            if now {
                // Snappy with a visible overshoot: the word must read as
                // landing on the beat, not drifting in after it.
                withAnimation(.spring(response: 0.28, dampingFraction: 0.58)) { landed = true }
            } else {
                // Seeking backwards: vanish at once, ready to pop in again.
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { landed = false }
            }
        }
    }

    /// The word itself - type or cutouts - plus its symbol for the Visual styles.
    private func label(color: Color) -> some View {
        HStack(spacing: em * 0.25) {
            if cutouts {
                RansomText(text: plan.text, height: em * 1.15, seed: seed, fallbackColor: color)
            } else {
                Text(plan.text).font(font).lineLimit(1).fixedSize()
            }
            if style.usesSymbols, let sym = WordSymbols.symbol(for: plan.text) {
                Image(systemName: sym).font(font)
            }
        }
        // Cutouts are photographs, not glyphs: the tint only reaches the
        // symbol and any character that has no cutout.
        .foregroundStyle(color)
    }

    private var textColor: Color {
        if showsSlab { return cutouts ? .black : palette.highlight.ink }
        if active { return .white }
        switch plan.rest {
        case .lyric: return palette.lyric
        case .secondary: return palette.secondary
        }
    }
}

/// Where a word starts from before it springs into place.
private struct EntranceEffect: ViewModifier {
    let kind: KineticPlanner.Entrance
    let landed: Bool
    let em: CGFloat

    func body(content: Content) -> some View {
        content
            // Opacity snaps in ahead of the spring, so the word is legible
            // from its first frame while the motion is still overshooting.
            .opacity(landed ? 1 : 0)
            .animation(.easeOut(duration: 0.07), value: landed)
            .scaleEffect(landed ? 1 : startScale)
            .rotationEffect(.degrees(landed ? 0 : startSpin))
            .offset(landed ? .zero : startOffset)
    }

    private var startScale: CGFloat {
        switch kind {
        case .pop: return 0.2
        case .spin: return 0.4
        default: return 1
        }
    }
    private var startSpin: Double {
        switch kind {
        case .pop: return -14
        case .spin: return 35
        default: return 0
        }
    }
    private var startOffset: CGSize {
        switch kind {
        case .slideLeft:  return CGSize(width: -em * 2.2, height: 0)
        case .slideRight: return CGSize(width: em * 2.2, height: 0)
        case .drop:       return CGSize(width: 0, height: -em * 1.6)
        case .rise:       return CGSize(width: 0, height: em * 1.6)
        default:          return .zero
        }
    }
}
