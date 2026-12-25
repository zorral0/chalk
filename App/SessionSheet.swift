import ChalkCore
import SwiftUI

/// One gym session: what it came to, what was new, how it compares, and every set.
struct SessionSheet: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    @State private var asks = false

    var body: some View {
        Tall {
            if let s = model.session(id) {
                SheetHeader(title: s.name, detail: "\(Show.day(s.start)), \(Show.time(s.start))", close: { model.card = nil }) {
                    Menu {
                        Button("Edit", systemImage: "slider.horizontal.3") { model.modal = .fix(id) }
                        if !s.blocks.isEmpty {
                            Button("Do It Again", systemImage: "arrow.counterclockwise") { model.lift(model.routine(s.routine) ?? model.routines.first { $0.name == s.name } ?? routine(s)) }.disabled(model.gym.session != nil)
                            Button("Save as a Routine", systemImage: "square.stack.3d.up") { model.save(routine(s)); model.say("Saved as a routine") }
                            ShareLink(item: text(s)) { Label("Share as Text", systemImage: "square.and.arrow.up") }
                        }
                        Divider()
                        Button("Delete", systemImage: "trash", role: .destructive) { asks = true }
                    } label: { RoundLabel(name: "More", symbol: "ellipsis") }
                    .confirmationDialog("Delete this session?", isPresented: $asks, titleVisibility: .visible) { Button("Delete", role: .destructive) { model.delete(session: id) } } message: { Text("You can undo it right after. It’s kept for 30 days.") }
                }
                StatStrip(stats: [Stat(value: Show.clock(s.length), name: "Time", symbol: "stopwatch")] + (s.blocks.isEmpty ? [] : [Stat(value: "\(s.sets)", name: "Sets", symbol: "checkmark.circle", tint: .lifting), Stat(value: Show.volume(s.volume), name: "Lifted", symbol: "scalemass")]) + [Stat(value: s.load > 0 ? "\(Int(s.load.rounded()))" : "–", name: "Load", symbol: "bolt.fill")] + pulse(s), counts: true)
                let records = records(s)
                if !records.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(records, id: \.exercise.id) { r in
                            Button { model.modal = .exercise(r.exercise.id) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "trophy.fill").font(.subheadline).foregroundStyle(Color.lifting).frame(width: 22)
                                    VStack(alignment: .leading, spacing: 1) { Text(r.exercise.name).font(.body.weight(.semibold)); Text("\(r.feat.title), \(r.feat.amount)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
                                    Spacer(minLength: 4); Chevron()
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(Press())
                        }
                    }
                    .cardBox()
                }
                if let old = before(s) { compared(s, old) }
                if s.effort == nil {
                    VStack(alignment: .leading, spacing: 12) { CardTitle(title: "How hard did it feel?"); EffortPicker(value: Binding(get: { nil }, set: { v in var x = s; x.effort = v; model.save(x) }), tint: .lifting) }.cardBox()
                }
                if s.blocks.isEmpty { Text("This one came in without its exercises, so it counts toward your time and load but not your muscles.").font(.subheadline).foregroundStyle(.secondary).cardBox() }
                ForEach(Array(s.blocks.enumerated()), id: \.element.id) { i, b in block(b, s, after: i > 0 ? s.blocks[i - 1] : nil) }
                if let zones = s.pulse?.zones, zones.count == Zone.allCases.count, zones.reduce(0, +) > 30 { ZonesCard(times: Dictionary(uniqueKeysWithValues: zip(Zone.allCases, zones))) }
                if let e = s.effort { HStack { Text("Felt"); Spacer(); Text("\(Int(e)) of 10, \(EffortPicker.word(e).lowercased())").foregroundStyle(.secondary) }.font(.subheadline).cardBox() }
                if !s.note.isEmpty { Text(s.note).font(.subheadline).foregroundStyle(.secondary).cardBox() }
            }
        }
        .tint(.lifting)
    }

    private func block(_ b: Block, _ s: GymSession, after: Block?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let g = b.group, after?.group == g { Label("In turn with \(after?.exercise.name ?? "")", systemImage: "link").font(.footnote.weight(.semibold)).foregroundStyle(Color.lifting) }
            Button { model.modal = .exercise(b.exercise.id) } label: {
                HStack(spacing: 11) {
                    MoveIcon(exercise: b.exercise, size: 42, fill: .well)
                    VStack(alignment: .leading, spacing: 1) { Text(b.exercise.name).font(.headline).multilineTextAlignment(.leading); if let best = b.best { Text("About \(Show.rounded(best)) for one").font(.footnote).foregroundStyle(.secondary) } }
                    Spacer(minLength: 4); Chevron()
                }
                .contentShape(.rect)
            }
            .buttonStyle(Press())
            ForEach(Array(b.lifts.enumerated()), id: \.element.id) { i, l in
                HStack(spacing: 12) {
                    SetMark(lift: l, number: b.number(i))
                    Text(l.words(b.exercise.kind)).font(.body.weight(l.kind == .warmUp ? .regular : .semibold)).foregroundStyle(l.kind == .warmUp ? .secondary : .primary).monospacedDigit()
                    if b.exercise.kind == .eachHand, l.kilograms > 0 { Text("each hand").font(.footnote).foregroundStyle(.secondary) }
                    Spacer()
                    if let left = l.left, l.kind != .warmUp { Text(left == 0 ? "nothing left" : "\(left == 4 ? "4 or more" : "\(left)") left").font(.footnote).foregroundStyle(.secondary) }
                }
            }
            if !b.note.isEmpty { Text(b.note).font(.footnote).foregroundStyle(.secondary) }
        }
        .cardBox()
    }

    private func pulse(_ s: GymSession) -> [Stat] {
        guard let p = s.pulse else { return [] }
        return [Stat(value: "\(Int(p.average))", name: "Heart rate", symbol: "heart.fill", tint: .beating), Stat(value: "\(Int(p.highest))", name: "Highest", symbol: "arrow.up.heart")] + (p.energy.map { [Stat(value: "\(Int($0.rounded())) cal", name: "Active", symbol: "flame.fill")] } ?? [])
    }

    /// The same routine the time before.
    private func before(_ s: GymSession) -> GymSession? {
        guard !s.blocks.isEmpty else { return nil }
        return model.sessions.first { o in o.start < s.start && !o.blocks.isEmpty && ((s.routine != nil && o.routine == s.routine) || o.name == s.name) }
    }

    /// Only exercises done both times, since a longer session always comes to more.
    private func compared(_ s: GymSession, _ old: GymSession) -> some View {
        let rows = s.blocks.compactMap { b -> (Exercise, Double)? in
            guard let was = old.blocks.first(where: { $0.exercise.id == b.exercise.id })?.best, let now = b.best else { return nil }
            return (b.exercise, now - was)
        }
        let up = rows.filter { $0.1 > 0.4 }, down = rows.filter { $0.1 < -0.4 }, more = s.volume - old.volume
        return VStack(alignment: .leading, spacing: 8) {
            CardTitle(title: "Next to last time", detail: Show.day(old.start))
            if !rows.isEmpty { Text([up.isEmpty ? nil : "\(up.count) up", rows.count - up.count - down.count == 0 ? nil : "\(rows.count - up.count - down.count) the same", down.isEmpty ? nil : "\(down.count) down"].compactMap { $0 }.joined(separator: ", ") + ", by what you could lift once.").font(.subheadline).foregroundStyle(.secondary) }
            HStack(spacing: 10) {
                StatWell(stat: Stat(value: abs(more) < 0.5 ? "Same" : "\(more > 0 ? "+" : "−")\(Show.volume(abs(more)))", name: "Lifted", symbol: "scalemass"))
                StatWell(stat: Stat(value: s.sets == old.sets ? "Same" : "\(s.sets > old.sets ? "+" : "−")\(abs(s.sets - old.sets))", name: "Sets", symbol: "checkmark.circle"))
            }
        }
        .cardBox()
    }

    /// Lifts that beat everything before this session.
    private func records(_ s: GymSession) -> [(exercise: Exercise, feat: Gym.Feat)] {
        let tops = Gym.tops(model.sessions.filter { $0.start < s.start })
        return s.blocks.compactMap { b in
            guard let top = tops[b.exercise.id] else { return nil }
            return b.working.compactMap { l in Gym.feat(l, b.exercise.kind, over: top).map { ($0, l) } }.max { ($0.1.kilograms, $0.1.reps) < ($1.1.kilograms, $1.1.reps) }.map { (b.exercise, $0.0) }
        }
    }

    private func routine(_ s: GymSession) -> Routine {
        Routine(name: s.name, items: s.blocks.map { b in
            let w = b.lifts.filter(\.isSet), reps = w.map(\.reps), drops = b.lifts.count { $0.kind == .drop }
            var i = Routine.Item(b.exercise.id, sets: max(1, w.count), reps: (reps.min() ?? 8)...max(reps.min() ?? 8, reps.max() ?? 12), rest: model.you.rests[b.exercise.id] ?? 120)
            i.group = b.group; i.drops = drops > 0 ? drops : nil
            return i
        })
    }

    private func text(_ s: GymSession) -> String {
        "\(s.name), \(s.start.formatted(.dateTime.month(.wide).day()))\n\(Show.lasted(s.length)), \(Show.count(s.sets, "set")), \(Show.volume(s.volume))\n\n" + s.blocks.map { b in "\(b.exercise.name)\n" + b.working.map { "  \($0.words(b.exercise.kind))" }.joined(separator: "\n") }.joined(separator: "\n\n")
    }
}

/// The little square with a set's number, or what kind of set it was.
struct SetMark: View {
    var lift: Lift
    var number: Int
    var body: some View {
        Group { if lift.kind == .drop { Image(systemName: "arrow.turn.down.right") } else { Text(lift.kind == .warmUp ? "W" : lift.kind == .failed ? "F" : "\(number)") } }.font(.footnote.weight(.bold)).monospacedDigit()
            .foregroundStyle(lift.kind == .working ? Color.primary : lift.kind == .failed ? .lifting : Color(.secondaryLabel))
            .frame(width: 28, height: 28).background(Color.well, in: .rect(cornerRadius: 8))
            .accessibilityLabel(lift.kind == .warmUp ? "Warm-up" : lift.kind == .failed ? "Set \(number), to failure" : lift.kind == .drop ? "Drop set" : "Set \(number)")
    }
}
