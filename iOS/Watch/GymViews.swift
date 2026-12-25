import ChalkCore
import SwiftUI

/// One set, filled in already. The Crown changes whichever number is lit, and one tap says it's done.
struct SetPage: View {
    enum Field { case amount, weight }

    var exercise: Exercise
    var name: String
    var lift: Lift
    var last: Lift?
    /// "8–12 reps, 2 in reserve"
    var goal: String?
    var isFixing = false
    /// What goes on each side of the bar.
    var plates: String?
    /// The lightest there is and how far apart the weights lie, in kilograms.
    var weights: (base: Double, step: Double) = (0, Show.step)
    /// In front, so a pinch means this page.
    var isShown = true
    /// When holding began, for a plank and the like.
    var holding: Date?
    var turnReps: (Int) -> Void = { _ in }
    var turnWeight: (Double) -> Void = { _ in }
    var turnSeconds: (TimeInterval) -> Void = { _ in }
    var turnMeters: (Double) -> Void = { _ in }
    var hold: () -> Void = {}
    var done: () -> Void = {}
    @FocusState private var field: Field?

    private var isTimed: Bool { exercise.kind == .time }
    private var sign: String { exercise.kind == .bodyweight ? "+" : exercise.kind == .assisted ? "−" : "" }

    var body: some View {
        Fit { k in
            VStack(alignment: .leading, spacing: 0) {
                // The goal only has room under a short name.
                ViewThatFits(in: .horizontal) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(exercise.name).font(.system(size: 18 * k, weight: .bold))
                        if let goal, !isFixing { Text(goal).font(.system(size: max(12.5, 14 * k))).foregroundStyle(.secondary) }
                    }
                    .fixedSize()
                    Text(exercise.name).font(.system(size: 18 * k, weight: .bold)).lineLimit(2).minimumScaleFactor(0.65).lineSpacing(-3)
                }
                Group {
                    // While you're turning the weight, or taking some off for a drop, what to put on the bar is more use than anything else.
                    if field == .weight || lift.kind == .drop, let plates { (Text(lift.kind == .drop ? "Drop set   " : "").foregroundStyle(.secondary) + Text(plates).foregroundStyle(Color.lifting)).fontWeight(.semibold) } else {
                        (Text(name).foregroundStyle(Color.lifting).fontWeight(.semibold) + Text(last.map { "   Last \($0.words(exercise.kind))" } ?? "").foregroundStyle(.secondary))
                            .accessibilityLabel(name + (last.map { ", last time \($0.words(exercise.kind))" } ?? ""))
                    }
                }
                .font(.system(size: max(12.5, 14 * k))).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                Spacer(minLength: 4)
                HStack(spacing: 6) {
                    box(lift.kilograms > 0 ? sign + Show.weightOnly(lift.kilograms) : "–", exercise.kind == .eachHand ? "\(Show.weightName) each" : exercise.kind == .assisted ? "\(Show.weightName) of help" : Show.weightName, .weight, k)
                        .crown((lift.kilograms - weights.base) / weights.step, in: 0...240, quick: true) { turnWeight(weights.base + $0 * weights.step) }
                        .focused($field, equals: .weight)
                    amount(k)
                }
                Spacer(minLength: 4)
                buttons(k)
            }
        }
        .defaultFocus($field, .amount)
        .onAppear { field = .amount }
        .onChange(of: lift.id) { field = .amount }
    }

    @ViewBuilder private func amount(_ k: CGFloat) -> some View {
        if isTimed {
            Group {
                if let holding { TimelineView(.periodic(from: holding, by: 1)) { t in box(Show.clock(t.date.timeIntervalSince(holding).rounded(.down)), "of \(Int(lift.seconds ?? 0))", .amount, k) } } else { box("\(Int(lift.seconds ?? 0))", "sec", .amount, k) }
            }
            .crown((lift.seconds ?? 0) / 5, in: 0...120) { turnSeconds($0 * 5) }
            .focused($field, equals: .amount)
        } else if exercise.kind == .distance {
            let shown = Show.metric ? lift.meters ?? 0 : (lift.meters ?? 0) / 0.9144
            box(Show.stretchOnly(lift.meters ?? 0), Show.stretchName, .amount, k)
                .crown(shown / 5, in: 0...200) { turnMeters(Show.stretched($0 * 5)) }
                .focused($field, equals: .amount)
        } else {
            box("\(lift.reps)", lift.reps == 1 ? "rep" : "reps", .amount, k)
                .crown(Double(lift.reps), in: 0...100) { turnReps(Int($0)) }
                .focused($field, equals: .amount)
        }
    }

    @ViewBuilder private func buttons(_ k: CGFloat) -> some View {
        if isTimed, holding == nil, !isFixing {
            HStack(spacing: 6) {
                Button("Start", action: hold).buttonStyle(BigButton(tint: .lifting, filled: true, height: 46 * k)).handGestureShortcut(.primaryAction, isEnabled: isShown)
                Button(action: done) { Image(systemName: "checkmark") }.buttonStyle(BigButton(tint: .lifting, height: 46 * k)).frame(width: 50 * k).accessibilityLabel("Done Without the Clock")
            }
        } else {
            Button(isFixing ? "Save" : "Done", action: done).buttonStyle(BigButton(tint: .lifting, filled: true, height: 46 * k)).handGestureShortcut(.primaryAction, isEnabled: isShown)
        }
    }

    private func box(_ value: String, _ unit: String, _ which: Field, _ k: CGFloat) -> some View {
        let isLit = (field ?? .amount) == which
        return VStack(spacing: -1) {
            Text(value).font(.system(size: 32 * k, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).frame(height: 38 * k)
            Text(unit.uppercased()).font(.system(size: 12, weight: .heavy)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 5).frame(maxWidth: which == .weight ? .infinity : 66 * k, minHeight: 62 * k)
        .background(isLit ? Color.lifting.opacity(0.24) : Color.card, in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Color.lifting, lineWidth: isLit ? 2 : 0) }
        .contentShape(.rect)
        .onTapGesture { field = which }
        .accessibilityElement(children: .combine)
        .accessibilityHint(isLit ? "Turn the Crown to change it" : "Tap, then turn the Crown")
    }
}

/// The clock between sets, and what's coming. Right after a set it also asks how many more would have gone, since the next weights go by that.
struct RestPage: View {
    var left: TimeInterval
    var whole: TimeInterval
    var exercise: String
    /// "Set 3 of 4"
    var name: String
    /// "82.5 kg × 8"
    var next: String
    /// What to put on the bar for it.
    var plates: String?
    var rate: Double?
    var asks = false
    /// "Go lighter: 75 kg × 8"
    var hint: String?
    var isShown = true
    var tell: (Int) -> Void = { _ in }
    var useHint: () -> Void = {}
    var longer: () -> Void = {}
    var skip: () -> Void = {}

    var body: some View {
        Fit { k in
            VStack(spacing: 0) {
                if asks || hint != nil {
                    HStack(spacing: 9 * k) {
                        ring(58 * k, 19 * k, k)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(exercise).font(.system(size: max(13.5, 15 * k), weight: .bold)).lineLimit(2).minimumScaleFactor(0.85).lineSpacing(-2).fixedSize(horizontal: false, vertical: true)
                            Text(name).foregroundStyle(.secondary)
                            Text(next).fontWeight(.semibold).monospacedDigit()
                        }
                        .font(.system(size: max(12.5, 14 * k))).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                    }
                    Spacer(minLength: 3)
                    if let hint {
                        Button(hint, action: useHint).buttonStyle(BigButton(tint: .lifting, height: 40 * k))
                    } else {
                        Text("How many more would have gone?").font(.system(size: max(12, 13 * k))).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                        HStack(spacing: 5) {
                            ForEach(0..<4) { n in Button(n == 3 ? "3+" : "\(n)") { tell(n) }.buttonStyle(BigButton(tint: .lifting, height: 34 * k)).accessibilityLabel(n == 0 ? "None" : n == 3 ? "3 or more" : "\(n)") }
                        }
                        .padding(.top, 3 * k)
                    }
                } else {
                    ring((plates == nil ? 96 : 84) * k, (plates == nil ? 28 : 24) * k, k)
                    Spacer(minLength: 3)
                    VStack(spacing: 0) {
                        Text(exercise).font(.system(size: max(14, 16 * k), weight: .bold))
                        Text("\(name)   \(next)").font(.system(size: max(12.5, 14 * k))).foregroundStyle(.secondary).monospacedDigit()
                        if let plates { Text(plates).font(.system(size: max(12.5, 13 * k), weight: .semibold)).foregroundStyle(Color.lifting).monospacedDigit() }
                    }
                    .lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1).accessibilityElement(children: .combine)
                }
                Spacer(minLength: 4)
                HStack(spacing: 6) {
                    Button("+15 s", action: longer).buttonStyle(BigButton(tint: .white, height: 38 * k)).accessibilityLabel("Rest 15 seconds longer")
                    Button("Skip", action: skip).buttonStyle(BigButton(tint: .lifting, filled: true, height: 38 * k)).handGestureShortcut(.primaryAction, isEnabled: isShown).accessibilityLabel("Skip the Rest")
                }
            }
        }
    }

    private func ring(_ size: CGFloat, _ number: CGFloat, _ k: CGFloat) -> some View {
        let wide = size > 70 * k ? 8 * k : 6 * k
        return ZStack {
            Group {
                Circle().stroke(Color.well, lineWidth: wide)
                Circle().trim(from: 0, to: whole > 0 ? min(1, left / whole) : 0).stroke(Color.lifting, style: StrokeStyle(lineWidth: wide, lineCap: .round)).rotationEffect(.degrees(-90))
            }
            .padding(wide / 2)
            VStack(spacing: -2) {
                Text(Show.clock(left.rounded(.up))).font(.system(size: number, weight: .bold)).monospacedDigit()
                if let rate, size > 70 * k { HStack(spacing: 3) { Image(systemName: "heart.fill").foregroundStyle(Color.beating).font(.system(size: 10)); Text("\(Int(rate.rounded()))").font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(.secondary) } }
            }
        }
        .aspectRatio(1, contentMode: .fit).frame(maxWidth: size, maxHeight: size)
        .accessibilityElement(children: .ignore).accessibilityLabel("Rest, \(Int(left.rounded(.up))) seconds left")
    }
}

/// Nothing left to do, or nothing picked yet.
struct GymPausePage: View {
    var sets: Int
    var time: TimeInterval
    var isShown = true
    var add: () -> Void = {}
    var end: () -> Void = {}

    var body: some View {
        Fit { k in
            VStack(alignment: .leading, spacing: 0) {
                Text(sets > 0 ? "That’s all of it" : "What’s first?").font(.system(size: 20 * k, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(sets > 0 ? "\(Show.count(sets, "set")) in \(Show.lasted(time))" : "Pick an exercise. It fills in what you did last time.").font(.system(size: max(13, 15 * k))).foregroundStyle(.secondary).minimumScaleFactor(0.8)
                Spacer(minLength: 6)
                VStack(spacing: 6) {
                    if sets > 0 {
                        Button("End Session", action: end).buttonStyle(BigButton(tint: .lifting, filled: true)).handGestureShortcut(.primaryAction, isEnabled: isShown)
                        Button("Add Exercise", action: add).buttonStyle(BigButton(tint: .white))
                    } else {
                        Button("Add Exercise", action: add).buttonStyle(BigButton(tint: .lifting, filled: true)).handGestureShortcut(.primaryAction, isEnabled: isShown)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One exercise in the list of everything, with each set to tap and put right.
struct BlockRows: View {
    var block: Block
    var isSkipped: Bool
    var current: Int?
    /// Which round it belongs to, such as "A".
    var round: String?
    var open: (Int) -> Void = { _ in }
    var add: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                if let round { Text(round).font(.system(size: 13, weight: .heavy)).foregroundStyle(Color.lifting).accessibilityLabel("In turn, round \(round)") }
                Text(block.exercise.name).font(.system(size: 16, weight: .bold)).lineLimit(2)
                Spacer(minLength: 4)
                if isSkipped { Text("Skipped").font(.system(size: 13)).foregroundStyle(.secondary) }
            }
            ForEach(Array(block.lifts.enumerated()), id: \.element.id) { i, lift in
                Button { open(i) } label: {
                    HStack(spacing: 6) {
                        Text(lift.kind == .warmUp ? "W" : lift.kind == .drop ? "D" : "\(block.lifts[...i].count { $0.kind != .warmUp && $0.kind != .drop })").accessibilityLabel(lift.kind == .warmUp ? "Warm-up" : lift.kind == .drop ? "Drop set" : "Set \(block.lifts[...i].count { $0.kind != .warmUp && $0.kind != .drop })").font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary).frame(width: 16)
                        Text(lift.words(block.exercise.kind)).font(.system(size: 16, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(lift.done == nil ? .secondary : .primary)
                        Spacer(minLength: 2)
                        if let n = lift.left, lift.done != nil { Text("\(n) left").font(.system(size: 12.5)).foregroundStyle(.secondary).fixedSize() }
                        if lift.done != nil { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.lifting).accessibilityLabel("Done") }
                    }
                    .padding(.horizontal, 8).frame(minHeight: 38)
                    .background(i == current ? Color.lifting.opacity(0.24) : Color.card, in: .rect(cornerRadius: 10)).contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            Button("Add Set", action: add).buttonStyle(BigButton(tint: .lifting, height: 36))
        }
    }
}

/// What else there is to do with the set and the exercise on screen.
struct GymMenuBody: View {
    enum Door { case how, rest, swap }

    var flow: GymFlow
    var change: (@escaping (inout GymFlow) -> Void) -> Void = { _ in }
    var open: (Door) -> Void = { _ in }

    var body: some View {
        if let lift = flow.lift, let at = flow.at, let block = flow.block {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(flow.notes, id: \.self) { n in Text(n).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Color.card, in: .rect(cornerRadius: 14)) }
                Heading("This set")
                if flow.canWarmUp { Row("Warm Up First", "With lighter sets", "flame.fill", .lifting) { change { $0.addWarmUps() } } }
                if !flow.isFixing {
                    Row("Add a Set", "", "plus", .lifting) { change { $0.addSet(to: at.block) } }
                    if flow.canDrop { Row("Add a Drop Set", "Less on, straight after", "arrow.down.right", .lifting) { change { $0.addDrop() } } }
                }
                Row(lift.kind == .warmUp ? "Not a Warm-Up" : "It’s a Warm-Up", "", "flame", .lifting) { change { $0.toggleWarmUp() } }
                Row(flow.isFixing ? "Delete It" : "Leave It Out", "", flow.isFixing ? "trash" : "minus", .lifting) { change { $0.removeSet() } }
                if !flow.isFixing {
                    Heading("This exercise").padding(.top, 4)
                    Row("How to Do It", "", "figure.strengthtraining.traditional", .lifting) { open(.how) }
                    Row("Rest", Show.clock(flow.restTime), "timer", .lifting) { open(.rest) }
                    if let with = flow.partners.first { Row("Stop Taking Turns", "Now with \(with.name)", "arrow.triangle.2.circlepath", .lifting) { change { $0.unpair() } } }
                    else if let next = flow.nextExercise { Row("Take Turns", "With \(next.name)", "arrow.triangle.2.circlepath", .lifting) { change { $0.pairWithNext() } } }
                    if flow.canWait { Row("Do It Later", "Goes to the end", "arrow.down.to.line", .lifting) { change { $0.doLater() } } }
                    Row("Swap", "For another one", "arrow.left.arrow.right", .lifting) { open(.swap) }
                    Row("Skip \(block.lifts.contains { $0.done != nil } ? "the Rest of It" : "It")", "", "forward.end.fill", .lifting) { change { $0.skipExercise() } }
                }
            }
        }
    }
}

/// An exercise shown and explained, with what you did last time.
struct HowBody: View {
    var exercise: Exercise
    var last: [Lift] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if exercise.move != nil { MovePlayer(exercise: exercise, inset: 8).frame(height: 120).frame(maxWidth: .infinity).background(Color.card, in: .rect(cornerRadius: 16)) }
            Text(exercise.name).font(.system(size: 17, weight: .bold))
            Text(exercise.main.map(\.name).joined(separator: ", ")).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.lifting)
            ForEach(Array(exercise.steps.enumerated()), id: \.offset) { n, step in
                HStack(alignment: .firstTextBaseline, spacing: 7) { Text("\(n + 1)").fontWeight(.bold).monospacedDigit().foregroundStyle(Color.lifting); Text(step) }.font(.system(size: 15)).accessibilityElement(children: .combine)
            }
            if !last.isEmpty {
                Heading("Last time").padding(.top, 4)
                ForEach(last) { l in Text(l.words(exercise.kind)).font(.system(size: 15, weight: .semibold)).monospacedDigit() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// How long to rest after each set of an exercise.
struct RestTimePage: View {
    @State var seconds: TimeInterval
    var save: (TimeInterval) -> Void = { _ in }

    var body: some View {
        Fit { k in
            VStack(spacing: 6 * k) {
                Spacer(minLength: 0)
                Text(Show.clock(seconds)).font(.system(size: 48 * k, weight: .bold)).monospacedDigit().foregroundStyle(Color.lifting)
                    .crown(seconds / 15, in: 1...40) { seconds = $0 * 15 }
                Text("between sets").font(.system(size: 14)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Button { seconds = max(15, seconds - 15) } label: { Image(systemName: "minus") }.buttonStyle(BigButton(tint: .white, height: 38 * k)).accessibilityLabel("15 seconds less")
                    Button { seconds = min(600, seconds + 15) } label: { Image(systemName: "plus") }.buttonStyle(BigButton(tint: .white, height: 38 * k)).accessibilityLabel("15 seconds more")
                }
                Button("Save") { save(seconds) }.buttonStyle(BigButton(tint: .lifting, filled: true, height: 42 * k))
            }
        }
    }
}
