import ChalkCore
import SwiftUI

extension Wish.Aim {
    var name: String { switch self { case .muscle: "Build muscle"; case .strength: "Get stronger"; case .running: "Help my running" } }
    var words: String { switch self { case .muscle: "8 to 15 reps, plenty of sets"; case .strength: "3 to 6 reps on the big lifts, long rests"; case .running: "Heavy legs, calves and core, never sore" } }
    var symbol: String { switch self { case .muscle: "figure.strengthtraining.traditional"; case .strength: "scalemass.fill"; case .running: "figure.run" } }
}

extension Program {
    /// "2 reps in reserve", or what an easy week asks.
    func reserve(_ week: Int) -> String { isLight(week) ? "An easy week" : left(week).map { "\(Show.count($0, "rep")) in reserve" } ?? "As hard as you like" }
}

// MARK: On the Gym tab

/// Where you are in your program, and the next day of it.
struct ProgramCard: View {
    @Environment(AppModel.self) private var model
    var program: Program

    var body: some View {
        let p = program, spot = p.spot(model.sessions), busy = model.recorder.phase != .idle
        VStack(alignment: .leading, spacing: 14) {
            Button { model.modal = .program(p.id) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack { Text(p.name).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1); Spacer(); Text(p.weeks > 0 ? "Week \(min(spot.week + 1, p.weeks)) of \(p.weeks)" : "Week \(spot.week + 1)").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit(); Chevron() }
                    HStack(spacing: 5) { ForEach(p.days) { d in Capsule().fill(spot.isOver || spot.done.contains(d.id) ? Color.lifting : d.id == spot.next?.id ? .lifting.opacity(0.35) : .primary.opacity(0.1)).frame(height: 6) } }
                        .accessibilityElement().accessibilityLabel("\(spot.done.count) of \(p.days.count) days done this week")
                }
                .contentShape(.rect)
            }
            .buttonStyle(Press())
            if let day = spot.next.map({ p.shaped($0, week: spot.week) }) {
                Button { model.modal = .routine(day.id) } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) { Text(day.name).font(.title2.weight(.heavy)); Text("About \(day.minutes) min, \(p.reserve(spot.week).lowercased())").font(.subheadline).foregroundStyle(.secondary) }
                        ScrollView(.horizontal) { HStack(spacing: 7) { ForEach(day.items) { i in if let e = model.exercise(i.exercise) { MoveIcon(exercise: e, size: 50, fill: .well) } } }.padding(.horizontal, 16) }.scrollIndicators(.hidden).padding(.horizontal, -16)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(Press())
                // One thing at a time: with a session open, this goes back to it.
                if let now = model.gym.session { Button("Back to \(now.name)") { model.card = .lifting }.buttonStyle(WideStyle(tint: .lifting, filled: true)) } else { Button("Start") { model.lift(day) }.buttonStyle(WideStyle(tint: .lifting, filled: true)).disabled(busy) }
            } else {
                VStack(alignment: .leading, spacing: 4) { Text("You finished it").font(.title2.weight(.heavy)); Text("All \(p.weeks) weeks. The next one starts from the weights you’re at now.").font(.subheadline).foregroundStyle(.secondary) }
                Button("Make the Next One") { model.modal = .builder }.buttonStyle(WideStyle(tint: .lifting, filled: true))
            }
        }
        .cardBox()
    }
}

// MARK: Making one

/// A few questions, and a program comes out.
struct BuilderPage: View {
    @Environment(AppModel.self) private var model
    @State private var wish = Wish()
    @State private var kit = Kit.gym
    @State private var made: Program?
    @State private var ready = false

    /// What there is to lift with, when you haven't told about a gym of your own.
    enum Kit: Hashable { case gym, home, bare, mine(UUID) }

    var body: some View {
        Page(title: "Make a Program") {
            question("How many days a week?") { Pills(options: (2...6).map { ($0, "\($0)") }, selection: $wish.days, tint: .lifting) }
            question("What’s it for?") {
                VStack(spacing: 8) {
                    ForEach(Wish.Aim.allCases, id: \.self) { a in
                        let on = wish.aim == a
                        Button { withAnimation(.snappy) { wish.aim = a; if a == .running { wish.days = min(4, wish.days) } } } label: {
                            HStack(spacing: 12) {
                                Image(systemName: a.symbol).font(.title3.weight(.semibold)).frame(width: 30)
                                VStack(alignment: .leading, spacing: 1) { Text(a.name).font(.body.weight(.semibold)); Text(a.words).font(.footnote).opacity(0.75) }
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(on ? Color.onFill : .primary).padding(.horizontal, 14).frame(minHeight: 58).background(on ? Color.lifting : .well, in: .rect(cornerRadius: 14)).contentShape(.rect)
                        }
                        .buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            question("How long have you been lifting?") { Pills(options: [(.new, "I’m New"), (.some, "A While"), (.years, "Years")], selection: $wish.level, tint: .lifting) }
            question("How many minutes each time?") { Pills(options: [30, 45, 60, 75, 90].map { ($0, "\($0)") }, selection: $wish.minutes, tint: .lifting) }
            question("What do you have?") {
                if model.you.gyms.isEmpty { Pills(options: [(.gym, "A Gym"), (.home, "Dumbbells"), (.bare, "Nothing")], selection: $kit, tint: .lifting) } else {
                    Menu { Picker("Where", selection: $kit) { ForEach(model.you.gyms) { Text($0.name).tag(Kit.mine($0.id)) }; Text("Any full gym").tag(Kit.gym); Text("Only dumbbells").tag(Kit.home); Text("Nothing").tag(Kit.bare) } } label: { HStack { Text(kitName); Spacer(); Image(systemName: "chevron.up.chevron.down").imageScale(.small) }.font(.body.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 46).background(Color.lifting.opacity(0.13), in: .rect(cornerRadius: 12)).contentShape(.rect) }
                }
            }
            question("Anything that should get more?", "Up to three") { chips(wish.focus) { m in if wish.focus.contains(m) { wish.focus.remove(m) } else if wish.focus.count < 3 { wish.focus.insert(m); wish.spare.remove(m) } } }
            question("Anything that hurts?", "Left out") { chips(wish.spare) { m in if wish.spare.contains(m) { wish.spare.remove(m) } else { wish.spare.insert(m); wish.focus.remove(m) } } }
            Button("See It") { made = Builder.make(wish, having: gear) }.buttonStyle(WideStyle(tint: .lifting, filled: true))
            Text("Made by rules from published research: every muscle about twice a week, big lifts first, and weeks that get harder before an easy one. If something hurts, ask a physio rather than an app.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 10)
        }
        .tint(.lifting)
        .sheet(item: $made) { p in ProgramPreview(program: p).own() }
        .onAppear {
            guard !ready else { return }
            ready = true
            // The next one starts from what you asked for last time.
            if let w = model.program?.wish { wish = w } else if model.runs.count > 20, model.sessions.count < 5 { wish.aim = .running; wish.days = 2 }
            if let g = model.you.gyms.first(where: { $0.id == model.you.gym }) ?? model.you.gyms.first { kit = .mine(g.id) }
            if Rehearsal.value("--shows") == "made" { made = Builder.make(wish, having: gear) }
        }
    }

    private var gear: Set<Gear> {
        switch kit {
        case .gym: Set(Gear.allCases)
        case .home: [.dumbbell, .bench, .none]
        case .bare: [.none, .pullUpBar, .bars]
        case .mine(let id): model.you.gyms.first { $0.id == id }?.gear.union([.none]) ?? Set(Gear.allCases)
        }
    }
    private var kitName: String { switch kit { case .gym: "Any full gym"; case .home: "Only dumbbells"; case .bare: "Nothing"; case .mine(let id): model.you.gyms.first { $0.id == id }?.name ?? "Your gym" } }

    private func question(_ title: String, _ detail: String? = nil, @ViewBuilder _ inside: () -> some View) -> some View { VStack(alignment: .leading, spacing: 12) { CardTitle(title: title, detail: detail); inside() }.cardBox() }

    private func chips(_ on: Set<Muscle>, _ tap: @escaping (Muscle) -> Void) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
            ForEach(Muscle.allCases, id: \.self) { m in
                let on = on.contains(m)
                Button(m.name) { withAnimation(.snappy) { tap(m) } }.font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(on ? Color.onFill : .primary).frame(maxWidth: .infinity, minHeight: 38).background(on ? Color.lifting : .well, in: .rect(cornerRadius: 11)).buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// Programs that are already made.
struct ShelfPage: View {
    @Environment(AppModel.self) private var model
    @State private var all: [Builder.Ready] = []
    @State private var open: Program?

    var body: some View {
        Page(title: "Ready-Made", detail: "Change anything you like") {
            ForEach(all) { r in
                Button { open = r.program } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        CardTitle(title: r.program.name, detail: "\(r.program.days.count) days", opens: true)
                        HStack(spacing: 6) { ForEach(Array(icons(r.program).enumerated()), id: \.offset) { _, e in MoveIcon(exercise: e, size: 44, fill: .well) } }
                        Text(r.words).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Text("About \(r.program.days.map(\.minutes).max() ?? 0) min, \(r.program.weeks) weeks").font(.footnote.weight(.semibold)).foregroundStyle(Color.lifting).monospacedDigit()
                    }
                    .cardBox().contentShape(.rect)
                }
                .buttonStyle(Press())
            }
        }
        .tint(.lifting)
        .sheet(item: $open) { p in ProgramPreview(program: p).own() }
        .onAppear { if all.isEmpty { all = Builder.ready() } }
    }

    private func icons(_ p: Program) -> [Exercise] {
        var seen: Set<String> = []
        // The first two of each day say the most about it.
        return p.days.flatMap { $0.items.prefix(2) }.filter { seen.insert($0.exercise).inserted }.compactMap { model.exercise($0.exercise) }.prefix(6).map { $0 }
    }
}

/// A program before you've taken it: look through it, swap what you don't like, then start.
private struct ProgramPreview: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var program: Program
    @State private var swaps: Place?
    @State private var asks = false
    private struct Place: Identifiable { var day, item: Int; var id: [Int] { [day, item] } }

    var body: some View {
        Page(title: program.name, detail: "\(program.days.count) days a week, \(program.weeks) weeks") {
            Weeks(program: program, spot: nil)
            ProgramMuscles(program: program)
            ForEach(Array(program.days.enumerated()), id: \.element.id) { d, day in
                VStack(spacing: 0) {
                    CardTitle(title: day.name, detail: "About \(day.minutes) min").padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 4)
                    ForEach(Array(day.items.enumerated()), id: \.element.id) { i, item in
                        if let e = model.exercise(item.exercise) { DayRow(exercise: e, item: item, isJoined: item.group != nil && i > 0 && day.items[i - 1].group == item.group) { Button("Swap \(e.name)", systemImage: "arrow.left.arrow.right") { swaps = Place(day: d, item: i) }.labelStyle(.iconOnly).font(.subheadline.weight(.semibold)).foregroundStyle(Color.lifting).frame(width: 40, height: 40).contentShape(.rect) } }
                    }
                }
                .padding(.bottom, 6).background(Color.card, in: .rect(cornerRadius: 22))
            }
            Button("Copy the Days to My Routines") { copy() }.font(.subheadline.weight(.semibold)).frame(minHeight: 44).foregroundStyle(Color.lifting)
        }
        .safeAreaInset(edge: .bottom) {
            Button("Follow This Program") { if model.program != nil { asks = true } else { take() } }.buttonStyle(WideStyle(tint: .lifting, filled: true)).padding(.horizontal, 16).padding(.bottom, 8).background { LinearGradient(colors: [.page.opacity(0), .page], startPoint: .top, endPoint: .center).padding(.top, -26).ignoresSafeArea() }
                .confirmationDialog("Swap programs?", isPresented: $asks, titleVisibility: .visible) { Button("Follow This One") { take() } } message: { Text("You’re on “\(model.program?.name ?? "")”. It stays in your list, and you can go back to it.") }
        }
        .tint(.lifting)
        .sheet(item: $swaps) { x in
            ExercisePicker(title: "Do This Instead", near: model.exercise(program.days[x.day].items[x.item].exercise)) { e in if let e = e.first { program.days[x.day].items[x.item].exercise = e.id }; swaps = nil }.own()
        }
    }

    private func take() {
        program.start = .now
        model.follow(program)
        dismiss()
        Task { try? await Task.sleep(for: .milliseconds(300)); model.modal = nil; model.tab = .gym }
    }
    private func copy() {
        for var d in program.days { d.id = UUID(); d.folder = program.name; for i in d.items.indices { d.items[i].id = UUID() }; model.save(d) }
        dismiss()
        Task { try? await Task.sleep(for: .milliseconds(300)); model.modal = nil; model.say("In your routines, in a folder") }
    }
}

/// One exercise of a day, with what it asks.
private struct DayRow<Trailing: View>: View {
    var exercise: Exercise
    var item: Routine.Item
    var isJoined: Bool
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 12) {
            MoveIcon(exercise: exercise, size: 42, fill: .well)
                .overlay(alignment: .top) { if isJoined { Capsule().fill(Color.lifting).frame(width: 4, height: 14).offset(y: -14) } }
            VStack(alignment: .leading, spacing: 1) {
                Text(exercise.name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.85)
                Text("\([.time, .distance].contains(exercise.kind) ? Show.count(item.sets, "set") : "\(item.sets) × \(Show.reps(item.low, item.high))"), \(Show.clock(item.rest)) rest").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer(minLength: 4)
            trailing
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 7)
    }
}

// MARK: The one you're on

struct ProgramPage: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    @State private var day: Day?
    @State private var names = false
    @State private var name = ""
    @State private var asks = false
    private struct Day: Identifiable { let id: UUID }

    var body: some View {
        if let p = model.programs.first(where: { $0.id == id }) {
            let mine = model.you.program == id, spot = p.spot(model.sessions)
            Page(title: p.name, detail: spot.isOver ? "Finished" : p.weeks > 0 ? "Week \(spot.week + 1) of \(p.weeks)" : "Week \(spot.week + 1)") {
                Menu {
                    if mine, let next = spot.next { Button("Skip \(next.name)", systemImage: "forward.end") { var x = p; x.skipped += 1; withAnimation { model.save(x) } } }
                    if mine { Button("Stop Following It", systemImage: "stop") { model.follow(nil); model.modal = nil } } else { Button("Follow It Again", systemImage: "play") { model.follow(p) } }
                    Button("Rename", systemImage: "pencil") { name = p.name; names = true }
                    Button("Make a New One", systemImage: "wand.and.stars") { model.modal = .builder }
                    Divider()
                    Button("Delete", systemImage: "trash", role: .destructive) { asks = true }
                } label: { RoundLabel(name: "More", symbol: "ellipsis") }
                    .confirmationDialog("Delete this program?", isPresented: $asks, titleVisibility: .visible) { Button("Delete", role: .destructive) { model.modal = nil; model.delete(program: id) } } message: { Text("What you’ve lifted stays in your log.") }
            } inside: {
                Weeks(program: p, spot: spot)
                ForEach(p.days) { d in
                    let shaped = p.shaped(d, week: min(spot.week, max(0, p.weeks - 1)))
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            Button { day = Day(id: d.id) } label: { HStack(spacing: 6) { if spot.done.contains(d.id) { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.lifting) }; Text(d.name).font(.headline); Chevron(); Spacer(minLength: 0) }.contentShape(.rect) }.buttonStyle(Press())
                            if mine { Button("Start") { model.lift(d) }.font(.subheadline.weight(.bold)).foregroundStyle(d.id == spot.next?.id ? Color.onFill : .lifting).padding(.horizontal, 16).frame(height: 34).background(d.id == spot.next?.id ? Color.lifting : .lifting.opacity(0.13), in: .capsule).buttonStyle(Press()).disabled(model.gym.session != nil || model.recorder.phase != .idle) }
                        }
                        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 4)
                        ForEach(Array(shaped.items.enumerated()), id: \.element.id) { i, item in if let e = model.exercise(item.exercise) { DayRow(exercise: e, item: item, isJoined: item.group != nil && i > 0 && shaped.items[i - 1].group == item.group) {} } }
                    }
                    .padding(.bottom, 8).background(Color.card, in: .rect(cornerRadius: 22))
                }
                ProgramMuscles(program: p)
                let others = model.programs.filter { $0.id != id }
                if !others.isEmpty {
                    VStack(spacing: 0) {
                        CardTitle(title: "Your other programs").padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 4)
                        ForEach(others) { o in Button { model.modal = .program(o.id) } label: { HStack { VStack(alignment: .leading, spacing: 1) { Text(o.name).font(.body.weight(.semibold)); Text("From \(o.start.formatted(.dateTime.month(.abbreviated).day()))").font(.footnote).foregroundStyle(.secondary) }; Spacer(); Chevron() }.padding(.horizontal, 16).padding(.vertical, 10).contentShape(.rect) }.buttonStyle(Press()) }
                    }
                    .background(Color.card, in: .rect(cornerRadius: 22))
                }
            }
            .tint(.lifting)
            .sheet(item: $day) { d in RoutinePage(id: d.id).own() }
            .alert("Rename", isPresented: $names) { TextField("Name", text: $name); Button("Cancel", role: .cancel) {}; Button("Save") { var x = p; x.name = name.trimmingCharacters(in: .whitespaces); if !x.name.isEmpty { model.save(x) } } }
        }
    }
}

/// All the weeks at a glance: a box for each day, taller the closer to your limit.
private struct Weeks: View {
    var program: Program
    var spot: Program.Spot?

    var body: some View {
        if program.weeks > 1 {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: "The weeks", detail: spot.map { $0.isOver ? "All done" : program.reserve($0.week) })
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(0..<program.weeks, id: \.self) { w in
                        let left = program.left(w) ?? 2, tall = program.isLight(w) ? 20.0 : 20 + Double(4 - left) * 15, now = spot?.week == w && spot?.isOver == false, done = spot.map { $0.isOver || $0.week > w } ?? false
                        VStack(spacing: 5) {
                            HStack(alignment: .bottom, spacing: 2) {
                                ForEach(Array(program.days.enumerated()), id: \.element.id) { _, d in
                                    RoundedRectangle(cornerRadius: 2.5).fill(spot == nil ? Color.lifting.opacity(program.isLight(w) ? 0.35 : 0.8) : done || (now && spot!.done.contains(d.id)) ? Color.lifting : .lifting.opacity(0.2)).frame(height: tall)
                                }
                            }
                            Text(program.isLight(w) ? "easy" : "\(left)").font(.caption.weight(now ? .heavy : .medium)).foregroundStyle(now ? Color.lifting : .secondary).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement().accessibilityLabel("Week \(w + 1): \(program.reserve(w))\(now ? ", now" : done ? ", done" : "")")
                    }
                }
                Text("The number is how many reps to keep in reserve: stop a set when you could still do that many. It comes down as the weeks go on\(program.endsLight ? ", then an easy week lets you recover" : "").").font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .cardBox()
        }
    }
}

private struct ProgramMuscles: View {
    @Environment(AppModel.self) private var model
    var program: Program
    var body: some View {
        let sets = program.sets(model.exercise), top = sets.sorted { ($0.value, $1.key.name) > ($1.value, $0.key.name) }
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(title: "Sets in a week")
            HStack(spacing: 18) {
                BodyBadge(sets: sets, full: 10, height: 150)
                VStack(alignment: .leading, spacing: 5) { ForEach(top.prefix(7), id: \.key) { m, n in HStack { Text(m.name); Spacer(); Text(Show.sets((n * 2).rounded() / 2)).fontWeight(.semibold).monospacedDigit() }.font(.subheadline) } }
            }
        }
        .cardBox()
    }
}
