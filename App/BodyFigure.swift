import ChalkCore
import SwiftUI

// The body, front and back, with each muscle shaded by how many sets it has had. It's all drawn here as curves:
// one half is written down, and the other half is its mirror image.

/// Fits whatever space it gets. Leave out `side` for front and back together.
struct BodyFigure: View {
    enum Side: CaseIterable { case front, back }

    var sets: [Muscle: Double]
    /// How many sets give the strongest color. It stays the same from day to day, so a light day looks light.
    var full: Double
    var side: Side?
    var picked: Muscle?
    var onPick: ((Muscle) -> Void)?

    init(sets: [Muscle: Double], full: Double = 10, side: Side? = nil, picked: Muscle? = nil, onPick: ((Muscle) -> Void)? = nil) {
        self.sets = sets
        self.full = full
        self.side = side
        self.picked = picked
        self.onPick = onPick
    }

    var body: some View {
        let sheet = Sheet(sides: side.map { [$0] } ?? Side.allCases)
        Canvas { ink, size in sheet.draw(in: ink, size: size, sets: sets, full: full, picked: picked) }
            .accessibilityHidden(true)
            .overlay {
                GeometryReader { space in
                    ForEach(sheet.names(in: space.size), id: \.muscle) { name(of: $0.muscle, in: $0.box) }
                    if let onPick {
                        Color.clear.contentShape(.rect).accessibilityHidden(true)
                            .onTapGesture { spot in if let m = sheet.muscle(at: spot, in: space.size) { onPick(m) } }
                    }
                }
            }
            .aspectRatio(sheet.shape, contentMode: .fit)
    }

    /// Nothing to look at. It's here for VoiceOver.
    private func name(of m: Muscle, in box: CGRect) -> some View {
        let n = sets[m] ?? 0
        return Color.clear.frame(width: box.width, height: box.height).position(x: box.midX, y: box.midY)
            .accessibilityElement()
            .accessibilityLabel(m.name)
            .accessibilityValue(n > 0 ? "\(Show.sets(n)) \(n == 1 ? "set" : "sets")" : "No sets")
            .accessibilityAddTraits(onPick == nil ? [] : .isButton)
            .accessibilityAddTraits(m == picked ? .isSelected : [])
            .accessibilityAction { onPick?(m) }
    }

    /// 0 for no sets, then 1 to 4. Only a muscle that has had them all gets 4.
    static func step(sets: Double, full: Double) -> Int { sets > 0 && full > 0 ? min(4, 1 + Int(sets / full * 3 + 0.001)) : 0 }

    static func color(_ step: Int) -> Color {
        switch step {
        case ..<1: Color(0xC4CEC9, 0x45534C)
        case 1: Color(0xD0C1F6, 0x4C4084)
        case 2: Color(0xAF97EC, 0x6554AC)
        case 3: Color(0x8D6EE1, 0x856FD4)
        default: .lifting
        }
    }
}

/// Front and back, small enough for a row in a list or a corner of a picture.
struct BodyBadge: View {
    var sets: [Muscle: Double]
    var full = 10.0
    var height: CGFloat = 60

    var body: some View {
        let sheet = Sheet(sides: BodyFigure.Side.allCases)
        Canvas { ink, size in sheet.draw(in: ink, size: size, sets: sets, full: full) }
            .frame(width: height * sheet.shape, height: height)
            .accessibilityElement()
            .accessibilityLabel(most.isEmpty ? "No muscles trained yet" : "Trained most: " + most.formatted())
    }

    private var most: [String] { sets.filter { $0.value > 0 }.sorted { ($1.value, $0.key.name) < ($0.value, $1.key.name) }.prefix(3).map(\.key.name) }
}

/// What the colors mean.
struct MuscleKey: View {
    var full = 10.0
    @ScaledMetric(relativeTo: .caption) private var tall = 10.0

    var body: some View {
        HStack(spacing: 8) {
            Text("No sets")
            HStack(spacing: 3) {
                ForEach(0..<5, id: \.self) { RoundedRectangle(cornerRadius: tall * 0.3).fill(BodyFigure.color($0)).frame(width: tall * 2, height: tall) }
            }
            Text("\(Show.sets(full)) or more")
        }
        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        .accessibilityElement()
        .accessibilityLabel("A stronger color means more sets, up to \(Show.sets(full)) or more")
    }
}

/// One or two bodies side by side, and where everything on them ends up.
private struct Sheet {
    var sides: [BodyFigure.Side]

    static let skin = Color(0xDCE4E0, 0x2E3833), bone = Color(0xD0D9D4, 0x38443E), line = Color(0xB3C0B9, 0x56645D), pick = Color(0x1B1530, 0xFFFFFF)

    private var width: Double { Double(sides.count) * (Anatomy.width + Anatomy.between) - Anatomy.between }
    var shape: Double { width / Anatomy.height }

    private func places(in size: CGSize) -> [(body: Anatomy, move: CGAffineTransform)] {
        let k = min(size.width / width, size.height / Anatomy.height)
        let left = (size.width - width * k) / 2 + Anatomy.width / 2 * k, top = (size.height - Anatomy.height * k) / 2 + Anatomy.above * k
        return sides.enumerated().map { i, s in
            (s == .front ? .front : .back, CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: left + Double(i) * (Anatomy.width + Anatomy.between) * k, ty: top))
        }
    }

    func draw(in ink: GraphicsContext, size: CGSize, sets: [Muscle: Double], full: Double, picked: Muscle? = nil) {
        for (body, move) in places(in: size) where move.a > 0 {
            var ink = ink
            ink.concatenate(move)
            // Gaps thinner than about half a point would only look dirty.
            let gap = StrokeStyle(lineWidth: max(Anatomy.gap, 0.45 / move.a), lineJoin: .round)
            let shade = { (m: Muscle?) in m.map { BodyFigure.color(BodyFigure.step(sets: sets[$0] ?? 0, full: full)) } ?? Self.bone }
            ink.fill(body.skin, with: .color(Self.skin))
            var inside = ink
            inside.clip(to: body.skin)
            for p in body.parts { inside.fill(p.path, with: .color(shade(p.muscle))) }
            inside.stroke(body.edges, with: .color(Self.skin), style: gap)
            if let picked, let path = body.whole[picked] {
                // A ring around the lot, then the muscle again on top of it.
                ink.stroke(path, with: .color(Self.pick), style: StrokeStyle(lineWidth: gap.lineWidth + 3.6 / move.a, lineJoin: .round))
                ink.fill(path, with: .color(shade(picked)))
                ink.stroke(path, with: .color(Self.skin), style: gap)
            }
            guard move.a > 0.2 else { continue }
            inside.fill(body.cuts, with: .color(Self.skin.opacity(0.4)))
            inside.stroke(body.lines, with: .color(Self.line), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
    }

    /// The muscle under a finger, or the nearest one within 10 points.
    func muscle(at spot: CGPoint, in size: CGSize) -> Muscle? {
        // Folded onto the half that's written down, so left and right always agree.
        let bodies = places(in: size).filter { $0.move.a > 0 }.map { body, move in
            let p = spot.applying(move.inverted())
            return (body: body, x: abs(p.x), y: p.y, k: move.a)
        }
        for reach in [0.0, 5, 10] {
            for turn in stride(from: 0.0, to: reach == 0 ? 1 : 2 * .pi, by: .pi / 4) {
                for b in bodies {
                    let p = CGPoint(x: b.x + cos(turn) * reach / b.k, y: b.y + sin(turn) * reach / b.k)
                    if let m = b.body.parts.first(where: { $0.muscle != nil && $0.path.contains(p) })?.muscle { return m }
                }
            }
        }
        return nil
    }

    /// Each muscle once, on the side that shows more of it.
    func names(in size: CGSize) -> [(muscle: Muscle, box: CGRect)] {
        let places = places(in: size)
        return Muscle.allCases.compactMap { m in
            places.compactMap { p in p.body.boxes[m]?.applying(p.move) }.max { $0.width * $0.height < $1.width * $1.height }.map { (m, $0) }
        }
    }
}

/// The drawing. A head is 100 high and a body is 750, with zero on the middle line at the top of the head.
private struct Anatomy {
    /// Without a muscle it's a kneecap, a shin, an elbow or a heel, which never light up.
    struct Part { var muscle: Muscle?; var path: Path }
    var skin: Path, parts: [Part], edges = Path(), lines: Path, cuts: Path
    /// Every part of a muscle together, and the box around its main part.
    var whole: [Muscle: Path] = [:], boxes: [Muscle: CGRect] = [:]

    static let width = 352.0, height = 757.0, above = 2.5, between = 8.0, gap = 2.6
    static let front = Anatomy(frontMuscles, lines: frontLines, cuts: frontCuts), back = Anatomy(backMuscles, lines: backLines, cuts: backCuts)
    private static let half = outline.map { loop($0) }.reduce(CGMutablePath() as CGPath) { $0.union($1) }

    /// Muscles are written overlapping, each on top of the ones before it, and cut to what shows. Neighbors then share an edge, and one line along every edge leaves the same gap everywhere.
    init(_ muscles: [(Muscle?, String)], lines text: [String], cuts: [String]) {
        skin = Path(Self.half.union(Self.both(Self.half).cgPath))
        let drawn = muscles.map { loop($0.1) }
        parts = []
        var best: [Muscle: Double] = [:]
        for (i, (muscle, _)) in muscles.enumerated() {
            var p = drawn[i].intersection(Self.half)
            for over in drawn[(i + 1)...] where over.boundingBoxOfPath.intersects(p.boundingBoxOfPath) { p = p.subtracting(over) }
            let path = Self.both(p), box = p.boundingBoxOfPath
            parts.append(Part(muscle: muscle, path: path))
            edges.addPath(path)
            guard let muscle else { continue }
            whole[muscle, default: Path()].addPath(path)
            // VoiceOver taps the middle of the box, so a part that has its middle on the muscle comes first.
            let worth = box.width * box.height * (p.contains(CGPoint(x: box.midX, y: box.midY)) ? 1 : 0.01)
            if worth > best[muscle] ?? 0 { best[muscle] = worth; boxes[muscle] = box }
        }
        lines = Self.both(Self.together(text.map { loop($0, closed: false) }))
        self.cuts = Self.both(Self.together(cuts.map { loop($0) }))
    }

    private static func together(_ paths: [CGPath]) -> CGPath { paths.reduce(into: CGMutablePath()) { $0.addPath($1) } }
    private static func both(_ half: CGPath) -> Path {
        var p = Path(half)
        p.addPath(p, transform: CGAffineTransform(scaleX: -1, y: 1))
        return p
    }

    // MARK: The outline. It's the same from behind.

    static let outline = [
        // Head and ear.
        "-1 0!, 0 0!, 11 1.5, 21 7.5, 29 18, 33.5 32, 34.5 46, 33 60, 30 73, 24.5 84, 16.5 93.5, 8 99, 0 100!, -1 100!",
        "32 41!, 36.5 41.5, 38.5 47, 37 56, 34 62, 31 64!",
        // Neck, trunk and leg.
        "-1 70!, 22 70!, 21.8 88, 21.8 102, 24 114, 31.5 124.5, 45 131.5, 60 136.2, 78 142.4!, 96 160!, 92 190, 80 207!, 80 222, 77 244, 70.5 268, 64 291, 61 307, 62 322, 66.5 341, 73 364, 78.5 388, 81.5 412, 81.5 438, 78.5 468, 73 498, 66.5 524, 62 542, 61.5 556, 64 573, 66.5 592, 66.5 612, 63 637, 58 663, 54 686, 52.5 700, 54 712, 56.5 722, 61.5 731, 66 738, 67 743, 63 747, 56 748.5, 47 750.5, 38 751.5, 30 750.5, 26.5 746, 27.5 737, 30 727, 30 716, 28 706, 27 692, 24.5 672, 19 648, 14.5 624, 13 602, 15 580, 17 562, 16 545, 13.5 522, 10 492, 7.5 460, 5.5 428, 3.5 404, 0 392!, -1 392!",
        // Arm.
        "62 138.5!, 75 141.8, 88 145.5, 99.5 153, 107.5 165, 111 180, 113 198, 116 216, 120 236, 124 256, 127.5 273, 132 289, 137 304, 140.5 321, 143 340, 146 360, 149.5 379, 152 394, 154 406!, 129 408!, 129.5 396, 127.5 382, 121.5 362, 113.5 342, 107 324, 102.5 306, 99.5 290, 96.5 272, 92 254, 87 236, 82 219, 78 205, 70 180!",
        // Hand: palm, thumb, four fingers.
        "130 396!, 150 387!, 156 404, 160.5 416, 163.5 428, 161 438, 150 442, 139 441, 133 434, 130 420, 128 406",
        "129.5 398!, 135 412, 134 424, 131.6 434, 129.4 443, 127 447.2, 124.2 447, 122.4 443, 123 433, 124.5 420, 127 408",
        "133.5 428!, 142.5 428!, 145 444, 146.2 458, 146 465.5, 143.9 469.6, 140.8 469.4, 138.6 465.5, 137 455, 134.8 442",
        "141.5 428!, 151 428!, 153.6 446, 155 462, 154.8 470, 152.8 474.4, 149.6 474.2, 147.4 470, 146 459, 143.6 446",
        "149 428!, 159 427!, 161.6 442, 163.2 457, 163 465, 161.2 469.2, 158 469, 155.8 465, 154.4 456, 151.6 442",
        "156 426!, 162.5 424!, 166.6 436, 168.9 447, 169 453.6, 167.4 457.6, 164.6 457.6, 162.8 454, 161.4 446, 158.6 436",
    ]

    // MARK: The muscles

    static let frontMuscles: [(Muscle?, String)] = [
        (.upperBack, "22.5 108!, 31 123.5, 45 130.5, 62 135.5, 82 143.5!, 62 142, 47 139.5, 34 137!, 28.5 126"),
        (.abs, "78 190!, 28.6 200!, 30 299!, 20 345, 6 388!, 24 374, 42 356, 58 341, 70 334!, 62 316, 60 304, 66 280, 74 250, 80 220"),
        (.abs, "80 202!, 68 209, 56 215, 42 218!, 52 225, 65 227, 80 218!"),
        (.abs, "80 218!, 69 227, 58 233, 45 236.5!, 55 242, 66 243, 80 234!"),
        (.abs, "80 234!, 70 243, 61 249, 50 253!, 59 257, 68 258, 80 248!"),
        (.lats, "70 200!, 79 200!, 83 226, 78 252, 65 290!, 67 268, 69.5 248, 72 226"),
        (.abs, "0 196!, 28 200, 28 214, 29.5 239!, 14 235, 0 238!"),
        (.abs, "0 238!, 14 235, 29.5 239!, 31 252, 30.5 267!, 14 264, 0 267!"),
        (.abs, "0 267!, 14 264, 30.5 267!, 31 282, 30 299!, 14 297, 0 299!"),
        (.abs, "0 299!, 14 297, 30 299!, 28.5 322, 23 350, 14 374, 7 390!, 0 391!"),
        (.hips, "1 393!, 20 378, 50 348!, 42 382, 30 414, 19 446, 9 490!, 4 450"),
        (.quads, "74 390!, 88 426, 88 466, 80 502, 62 547!, 53 541, 51 528, 58 502, 65 468, 70 436"),
        (.quads, "34 440!, 33 486, 38 514, 44.5 530, 41 539.5, 30 542.5, 19 537.5, 12 524!, 11 504, 16 480, 25 456"),
        (.quads, "60 350!, 67 376, 71 408, 69 440, 63 476, 54 510, 45 530!, 37 512, 33 486, 33 456, 38 424, 46 394, 54 368"),
        (.hips, "55 340!, 60 350, 53 374, 41 408, 29 444, 20 478, 13 512, 12 534!, 8 520, 8 490, 14 460, 24 426, 36 392, 46 362"),
        (.hips, "62 318!, 76 356, 86 390, 86 446!, 79 432, 71 408, 64 384, 59 362, 55 340!"),
        (nil, "38.5 542, 45.5 544.5, 49.5 552, 46.5 562, 38.5 569, 30.5 562, 27.5 552, 31.5 544.5"),
        (nil, "46 571!, 54 580, 58.5 600, 57.5 626, 53 656, 46 690, 40 706!, 39 676, 40 640, 41 604"),
        (.calves, "14 640!, 35 624!, 38 650, 36.5 678, 29 708!, 18 690"),
        (.calves, "17 558!, 27 570, 35 592, 37 614, 34 634, 26 650, 17 664!, 9 616, 10 590"),
        (.calves, "60 558!, 72 580, 72 606, 68 636, 62 668, 53 700!, 53 672, 58 640, 61 608, 59 580"),
        (.triceps, "74 190!, 88 206, 94 236, 102 264, 109 282, 102 294!, 94 274, 86 244"),
        (.biceps, "76 178!, 98 206, 104 226, 109 250, 114 288!, 107 280, 100 262, 94 240, 89 214"),
        (.biceps, "90 192!, 110 200, 122 220, 126 244, 128 268, 122 282, 114 290!, 109 250, 104 226, 98 206"),
        (.forearms, "128 270!, 144 300, 150 342, 156 372, 152 392!, 145 379, 139.5 362, 137 346, 137 322, 134 298"),
        (.forearms, "98 286!, 112 291, 119 306, 125 332, 129.5 358, 130.5 390!, 122 372, 110 344, 100 318"),
        (.forearms, "125 256!, 134 280, 137 302, 137.5 324, 136.5 346, 137 368, 136.5 392!, 132 376, 129.5 356, 125 332, 119 308, 117 288"),
        (.chest, "0 147!, 12 143, 32 142, 56 144.5, 80 152!, 96 176, 94 190!, 78 201, 61 209.5, 43 213, 25 212, 10 207, 0 198!"),
        (.shoulders, "74 136!, 94 143, 110 158, 114 178, 116 200, 122 236!, 112 214, 106 190, 98 167, 86 146!"),
        (.shoulders, "60 138!, 74 138, 87 144!, 98 164, 106 188, 116 226!, 104 211, 94 198, 86 182, 77 162"),
    ]

    static let backMuscles: [(Muscle?, String)] = [
        (.lats, "8 224!, 38 224, 60 217, 78 207!, 86 206!, 86 236, 81 256, 73 280, 60 299, 44 318, 24 342!, 16 310, 8 262"),
        (.upperBack, "10 214!, 54 200, 72 190, 92 182!, 100 200, 90 207, 74 216, 58 222, 38 227, 10 226!"),
        (.upperBack, "30 160!, 62 150, 86 172, 98 190!, 80 193, 62 202, 44 213, 30 217, 12 214!, 18 190"),
        (.abs, "78 262!, 72 300, 72 320, 74 342!, 52 335, 22 344!, 44 316, 60 297"),
        (.hips, "16 350!, 28 340, 44 335, 66 337!, 76 358, 88 392, 84 424!, 70 390, 52 366, 26 352!"),
        (.lowerBack, "0 230!, 8 232!, 15 262, 21 294, 26 322, 27.5 340, 23 354, 12 364, 0 380!"),
        (.triceps, "79 210!, 84.5 201, 95 197, 103 218, 108 240, 111 262!, 107 275, 101 287!, 92 276, 86 252"),
        (.triceps, "96 196!, 114 212, 124 236, 129 258, 131 274!, 123 276, 116 270, 111 262!, 109 244, 104 222"),
        (.shoulders, "80 140!, 96 143, 111 158, 115 178, 117 200, 122 236!, 112 214, 106 192, 98 170, 88 152"),
        (.shoulders, "46 164!, 70 146, 87 146!, 98 166, 106 190, 117 229!, 104 212, 94 200, 82 188, 66 176"),
        (.upperBack, "0 134!, 18 145, 40 150, 62 148, 89 143!, 74 157, 54 166, 41 177, 30 196, 20 222, 10 248, 0 274!"),
        (.upperBack, "0 84!, 9 86, 15 96, 19 110, 27 122, 42 130, 62 135, 90 144!, 62 151, 40 152, 18 146, 0 136!"),
        (.hips, "0 390!, 22 410!, 19 440, 14 470, 8 508!, 5 460"),
        (.quads, "60 412!, 86 410!, 84 464, 77 502, 66 534, 60 552!, 60 500"),
        (.hamstrings, "18 404!, 40 418, 42.5 446, 41.5 478, 35 516, 24 552!, 18 536, 14 510, 14 480, 18 446"),
        (.hamstrings, "38 412!, 66 410, 71.5 440, 69 476, 65 510, 61 536, 60 562!, 51 536, 45 508, 41.5 478, 42.5 446"),
        (.glutes, "0 372!, 12 356, 28 350, 48 360, 65 377, 77 398, 84 418!, 69 426, 53 430, 36 430, 19 424, 7 412, 0 398!"),
        (.calves, "12 624!, 26 634, 38 622!, 39 650, 37 680, 29 708!, 18 690, 16 660"),
        (.calves, "41 618!, 54 632, 70 610!, 66 656, 60 690, 51.5 708!, 44 680, 41.5 650"),
        (.calves, "28 545!, 36 556, 39.6 578, 39.6 608, 35.5 634, 27 645, 14 638!, 9 608, 12 582, 18 562"),
        (.calves, "48 547!, 58 557, 70 580, 74 618!, 63 632, 54 636.5, 45 629, 40 606, 39.6 580, 42 560"),
        (.forearms, "98 288!, 108 296, 117 312, 126 336, 132 360, 132 390!, 124 376, 110 344, 100 318"),
        (.forearms, "109 298!, 120 292, 130 322, 138 354, 142 392!, 135 380, 132 360, 126 336, 117 312"),
        (.forearms, "127 262!, 138 286, 145 310, 150 346, 156 374, 151 392!, 144 380, 138 356, 130 324, 120 292!, 124 277"),
        (nil, "113 271, 119 278, 119.5 288, 113.5 295, 107.5 289, 107 278"),
        (nil, "40 700!, 43 715, 48.5 729, 50 740, 46.5 747.5, 39.5 749.5, 32.5 747.5, 29 740, 30.5 729, 37 715"),
    ]

    static let frontLines = [
        "27 82!, 18 93, 8 99.5, 0 101!", "18 100!, 13 116, 4.5 137!",
        "142.4 434!, 144.6 446, 146.2 462!", "151 434!, 153 446, 154.8 463!", "158.6 431!, 160.8 442, 162.6 454!",
        "38.5 750!, 38.5 743!", "46.5 749!, 46 742.5!", "53.5 748!, 52.5 741.5!", "59.5 746.5!, 58 740!",
    ]
    static let backLines = [
        "142.4 434!, 144.6 446, 146.2 462!", "151 434!, 153 446, 154.8 463!", "158.6 431!, 160.8 442, 162.6 454!",
    ]
    /// Which way the fibers run.
    static let frontCuts = [
        "82 170!, 58 163, 24 162!, 58 164.6", "84 184!, 62 190, 36 191!, 62 191.8",
        "76 148!, 89 172, 101 202!, 90.6 171.4", "94 153!, 105 176, 113 210!, 106.6 176",
        "58 384!, 57 430, 47 496!, 55 430", "77 436!, 74 468, 63 510!, 72 467", "28 476!, 28 500, 32 528!, 30 500",
        "22 582!, 26 606, 22 634!, 24 606",
    ]
    static let backCuts = [
        "76 214!, 56 232, 28 246!, 55 230.4", "79 226!, 60 254, 32 280!, 58.8 252.6", "77 246!, 62 274, 36 304!, 60.6 272.6",
        "58 159!, 32 176, 10 222!, 30.6 174.6", "16 366!, 44 380, 68 408!, 45 378.4", "7 386!, 28 398, 46 421!, 29 396.4",
        "28 430!, 30 470, 26 520!, 28 470", "56 434!, 57 470, 58 530!, 55 470",
        "26 562!, 27 590, 26 630!, 25 590", "55 562!, 57 590, 55 620!, 55 590",
        "91 212!, 98.6 236, 102 262!, 97.2 236.4", "80 160!, 91 182, 104 206!, 92.4 181",
    ]
}

/// A smooth line through points, written as "x y, x y". A point ending in "!" is a corner.
private func loop(_ text: String, closed: Bool = true) -> CGPath {
    let marks = text.split(separator: ",")
    let sharp = marks.map { $0.hasSuffix("!") }
    let at = marks.map { m -> CGPoint in
        let n = m.replacing("!", with: "").split(separator: " ").compactMap { Double($0) }
        return CGPoint(x: n[0], y: n[1])
    }
    let n = at.count
    // Which way the line is going as it passes each point.
    func way(_ i: Int) -> CGVector? {
        guard !sharp[i], closed || (i > 0 && i < n - 1) else { return nil }
        let a = at[(i + n - 1) % n], o = at[i], b = at[(i + 1) % n]
        let l = hypot(o.x - a.x, o.y - a.y), m = hypot(b.x - o.x, b.y - o.y)
        // The nearer neighbor counts for more.
        let dx = (o.x - a.x) * m / l + (b.x - o.x) * l / m, dy = (o.y - a.y) * m / l + (b.y - o.y) * l / m, d = max(0.001, hypot(dx, dy))
        return CGVector(dx: dx / d, dy: dy / d)
    }
    let p = CGMutablePath()
    p.move(to: at[0])
    for i in 0..<(closed ? n : n - 1) {
            let j = (i + 1) % n, a = at[i], b = at[j], reach = hypot(b.x - a.x, b.y - a.y) * 0.36
            var from = way(i).map { CGPoint(x: a.x + $0.dx * reach, y: a.y + $0.dy * reach) }
            var to = way(j).map { CGPoint(x: b.x - $0.dx * reach, y: b.y - $0.dy * reach) }
            // A corner leans toward where its neighbor is headed.
            if from == nil { let t = to ?? b; from = CGPoint(x: a.x + (t.x - a.x) * 0.5, y: a.y + (t.y - a.y) * 0.5) }
            if to == nil { let f = from ?? a; to = CGPoint(x: b.x + (f.x - b.x) * 0.5, y: b.y + (f.y - b.y) * 0.5) }
            p.addCurve(to: b, control1: from!, control2: to!)
        }
    if closed { p.closeSubpath() }
    return p
}
