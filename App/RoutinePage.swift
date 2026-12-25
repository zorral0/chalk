import ChalkCore
import SwiftUI

/// Making or changing a routine. A day of a program is changed the same way.
struct RoutinePage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: UUID?
    @State private var routine = Routine(name: "", items: [])
    @State private var ready = false
    @State private var adds = false
    @State private var orders = false
    @State private var swaps: Routine.Item?
    @State private var open: Routine.Item.ID?
    @State private var names = false
    @State private var folder = ""

    private var isDay: Bool { model.programs.contains { $0.days.contains { $0.id == routine.id } } }

    var body: some View {
        Page(title: id == nil ? "New Routine" : isDay ? "Day of \(model.programs.first { $0.days.contains { $0.id == routine.id } }?.name ?? "a Program")" : "Routine", close: { keep(); dismiss() }) {
            if id != nil {
                Menu {
                    Button("Copy to My Routines", systemImage: "plus.square.on.square") { copy() }
                    if !isDay { Button("Delete", systemImage: "trash", role: .destructive) { model.delete(routine: routine.id); routine.items = []; dismiss() } }
                } label: { RoundLabel(name: "More", symbol: "ellipsis") }
            }
        } inside: {
            VStack(spacing: 0) {
                TextField("Name", text: $routine.name).font(.headline).frame(minHeight: 50)
                if !isDay {
                    Divider()
                    HStack {
                        Text("Folder"); Spacer()
                        Menu {
                            Picker("Folder", selection: $routine.folder) { Text("None").tag(String?.none); ForEach(Array(Set(model.folders + [routine.folder].compactMap { $0 })).sorted(), id: \.self) { Text($0).tag(String?.some($0)) } }
                            Button("New Folder", systemImage: "folder.badge.plus") { folder = ""; names = true }
                        } label: { HStack(spacing: 4) { Text(routine.folder ?? "None"); Image(systemName: "chevron.up.chevron.down").imageScale(.small) }.contentShape(.rect) }
                    }
                    .frame(minHeight: 48)
                }
            }
            .padding(.horizontal, 16).background(Color.card, in: .rect(cornerRadius: 22))
            if !routine.items.isEmpty {
                HStack(spacing: 16) {
                    BodyBadge(sets: Gym.planned([routine], model.exercise), full: 6, height: 104)
                    VStack(alignment: .leading, spacing: 4) { Text(Show.count(routine.items.map(\.sets).reduce(0, +), "set")).font(.headline); Text("About \(Show.lasted(Double(routine.minutes) * 60))").font(.subheadline).foregroundStyle(.secondary) }
                    Spacer(minLength: 0)
                    if id != nil { Button("Start") { keep(); model.lift(model.routine(routine.id) ?? routine) }.font(.subheadline.weight(.bold)).foregroundStyle(Color.onFill).padding(.horizontal, 20).frame(height: 40).background(Color.lifting, in: .capsule).buttonStyle(Press()).disabled(model.gym.session != nil || model.recorder.phase != .idle) }
                }
                .cardBox()
            }
            ForEach(Array(routine.items.enumerated()), id: \.element.id) { i, item in card(i, item) }
            Button { adds = true } label: { Label("Add Exercises", systemImage: "plus") }.buttonStyle(WideStyle(tint: .lifting, filled: routine.items.isEmpty))
            if routine.items.count > 1 { Button { orders = true } label: { Label("Change the Order", systemImage: "arrow.up.arrow.down").font(.subheadline.weight(.semibold)).frame(minHeight: 44) }.foregroundStyle(Color.lifting) }
        }
        .tint(.lifting)
        .sheet(isPresented: $adds) { ExercisePicker(many: true) { all in withAnimation { routine.items += all.map { item($0) } }; adds = false }.own() }
        .sheet(item: $swaps) { x in ExercisePicker(title: "Do This Instead", near: model.exercise(x.exercise)) { e in if let e = e.first, let i = routine.items.firstIndex(where: { $0.id == x.id }) { routine.items[i].exercise = e.id }; swaps = nil }.own() }
        .sheet(isPresented: $orders) { ItemOrder(items: $routine.items).own() }
        .alert("New Folder", isPresented: $names) { TextField("Name", text: $folder); Button("Cancel", role: .cancel) {}; Button("Make") { let f = folder.trimmingCharacters(in: .whitespaces); if !f.isEmpty { routine.folder = f } } }
        .onAppear { if !ready { ready = true; if let r = model.routine(id) { routine = r } } }
        .onDisappear(perform: keep)
    }

    private func item(_ e: Exercise) -> Routine.Item { Routine.Item(e.id, sets: 3, reps: [.time, .distance].contains(e.kind) ? 1...1 : 8...12, rest: model.you.rests[e.id] ?? 120) }

    private func card(_ i: Int, _ item: Routine.Item) -> some View {
        let e = model.exercise(item.exercise), isOpen = open == item.id, counted = e.map { ![.time, .distance].contains($0.kind) } ?? true, joined = item.group != nil && i > 0 && routine.items[i - 1].group == item.group
        return VStack(alignment: .leading, spacing: 10) {
            if joined { Label("In turn with \(model.exercise(routine.items[i - 1].exercise)?.name ?? "")", systemImage: "link").font(.footnote.weight(.semibold)).foregroundStyle(Color.lifting) }
            HStack(spacing: 11) {
                Button { withAnimation(.snappy) { open = isOpen ? nil : item.id } } label: {
                    HStack(spacing: 11) {
                        if let e { MoveIcon(exercise: e, size: 46, fill: .well) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e?.name ?? item.exercise).font(.headline).multilineTextAlignment(.leading)
                            Text(words(item, counted)).font(.footnote).foregroundStyle(.secondary).monospacedDigit().multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down").font(.footnote.weight(.bold)).foregroundStyle(.tertiary).rotationEffect(.degrees(isOpen ? 180 : 0))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(Press()).accessibilityValue(isOpen ? "Open" : "Closed")
                Menu {
                    Button("Do Something Else Instead", systemImage: "arrow.left.arrow.right") { swaps = item }
                    Button("Remove", systemImage: "minus.circle", role: .destructive) { withAnimation { routine.items.removeAll { $0.id == item.id }; tidy() } }
                } label: { Image(systemName: "ellipsis").font(.headline).foregroundStyle(Color(.secondaryLabel)).frame(width: 40, height: 40).contentShape(.rect) }.accessibilityLabel("Change \(e?.name ?? "")")
            }
            if isOpen {
                Divider()
                Stepper(Show.count(item.sets, "set"), value: part(item, \.sets), in: 1...10).frame(minHeight: 40)
                if counted {
                    Stepper("From \(Show.count(item.low, "rep"))", value: Binding(get: { item.low }, set: { part(item, \.low).wrappedValue = $0; part(item, \.high).wrappedValue = max($0, item.high) }), in: 1...30).frame(minHeight: 40)
                    Stepper("To \(Show.count(item.high, "rep"))", value: Binding(get: { item.high }, set: { part(item, \.high).wrappedValue = $0; part(item, \.low).wrappedValue = min($0, item.low) }), in: 1...30).frame(minHeight: 40)
                    HStack { Text("Reps to keep in reserve"); Spacer(); Picker("Reps to keep in reserve", selection: part(item, \.left)) { Text("Up to me").tag(Int?.none); ForEach(0...4, id: \.self) { Text($0 == 0 ? "None" : "\($0)").tag(Int?.some($0)) } }.labelsHidden() }.frame(minHeight: 40)
                    Stepper((item.drops ?? 0) == 0 ? "No drop sets" : Show.count(item.drops ?? 0, "drop set"), value: Binding(get: { item.drops ?? 0 }, set: { part(item, \.drops).wrappedValue = $0 > 0 ? $0 : nil }), in: 0...3).frame(minHeight: 40)
                }
                Stepper("Rest \(Show.clock(item.rest))", value: part(item, \.rest), in: 15...600, step: 15).frame(minHeight: 40)
                if i + 1 < routine.items.count { Toggle("In turn with the next one", isOn: Binding(get: { item.group != nil && routine.items[min(i + 1, routine.items.count - 1)].group == item.group }, set: { join(i, $0) })).tint(.lifting).frame(minHeight: 40) }
                TextField("A note for this routine", text: Binding(get: { item.note ?? "" }, set: { part(item, \.note).wrappedValue = $0.isEmpty ? nil : $0 }), axis: .vertical).padding(12).background(Color.well, in: .rect(cornerRadius: 12))
            } else if let n = item.note { Label(n, systemImage: "list.clipboard").font(.footnote).foregroundStyle(.secondary) }
        }
        .monospacedDigit().cardBox(14)
    }

    private func words(_ i: Routine.Item, _ counted: Bool) -> String {
        [counted ? "\(i.sets) × \(Show.reps(i.low, i.high))" : Show.count(i.sets, "set"), i.drops.map { Show.count($0, "drop") }, i.left.map { $0 == 0 ? "to failure" : "\($0) in reserve" }, "\(Show.clock(i.rest)) rest"].compactMap { $0 }.joined(separator: ", ")
    }

    /// One part of an exercise, found by the exercise and not its place, so a row that's sliding away after Remove still has something to show.
    private func part<V>(_ item: Routine.Item, _ path: WritableKeyPath<Routine.Item, V>) -> Binding<V> {
        Binding(get: { (routine.items.first { $0.id == item.id } ?? item)[keyPath: path] }, set: { v in
            if let i = routine.items.firstIndex(where: { $0.id == item.id }) { routine.items[i][keyPath: path] = v }
        })
    }

    private func join(_ i: Int, _ on: Bool) {
        guard routine.items.indices.contains(i + 1) else { return }
        let free = (routine.items.compactMap(\.group).max() ?? 0) + 1
        withAnimation(.snappy) {
            if on {
                let g = routine.items[i].group ?? routine.items[i + 1].group ?? free, old = routine.items[i + 1].group
                routine.items[i].group = g
                for k in routine.items.indices where k == i + 1 || (old != nil && routine.items[k].group == old) { routine.items[k].group = g }
            } else {
                // Those after it go on as a round of their own, if there are two or more.
                let g = routine.items[i].group
                for k in routine.items.indices where k > i && routine.items[k].group == g { routine.items[k].group = free }
            }
            tidy()
        }
    }
    private func tidy() {
        let count = Dictionary(grouping: routine.items.compactMap(\.group)) { $0 }.mapValues(\.count)
        for i in routine.items.indices { if let g = routine.items[i].group, count[g] == 1 { routine.items[i].group = nil } }
    }

    private func copy() {
        keep()
        var c = routine
        c.id = UUID(); c.folder = nil
        for i in c.items.indices { c.items[i].id = UUID() }
        if model.routines.contains(where: { $0.name == c.name }) { c.name += " Copy" }
        model.save(c)
        dismiss()
        model.say("Copied to your routines")
    }

    /// Saved as you leave, unless there's nothing in it.
    private func keep() {
        guard ready, !routine.items.isEmpty, model.routine(routine.id) != routine else { return }
        if routine.name.trimmingCharacters(in: .whitespaces).isEmpty { routine.name = "My Routine" }
        model.save(routine)
    }
}

/// Drags the exercises of a routine into another order.
private struct ItemOrder: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var items: [Routine.Item]

    var body: some View {
        VStack(spacing: 8) {
            SheetHeader(title: "Order", close: { dismiss() }).padding(.horizontal, 16).padding(.top, 16)
            List {
                ForEach(items) { i in
                    HStack(spacing: 12) { if let e = model.exercise(i.exercise) { MoveIcon(exercise: e, size: 40, fill: .well); Text(e.name).font(.body.weight(.semibold)) } }.listRowBackground(Color.card)
                }
                .onMove { items.move(fromOffsets: $0, toOffset: $1) }.onDelete { items.remove(atOffsets: $0) }
            }
            .environment(\.editMode, .constant(.active)).scrollContentBackground(.hidden)
        }
        .background(Color.page).presentationBackground(Color.page).presentationDragIndicator(.visible).presentationDetents([.medium, .large]).tint(.lifting)
    }
}
