import ChalkCore
import SwiftUI

/// Putting right what was typed in a hurry between sets.
struct EditSessionPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var session: GymSession?
    @State private var adds = false

    var body: some View {
        Page(title: "Edit Session", close: { save(); dismiss() }) {
            if let old = model.session(id) {
                let s = Binding(get: { session ?? old }, set: { session = $0 })
                VStack(spacing: 0) {
                    TextField("Name", text: s.name).font(.headline).frame(minHeight: 50)
                    Divider()
                    TextField("How did it go?", text: s.note, axis: .vertical).lineLimit(2...8).padding(.vertical, 12)
                }
                .padding(.horizontal, 16).background(Color.card, in: .rect(cornerRadius: 22))
                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(title: "How hard did it feel?", detail: s.wrappedValue.effort == nil ? nil : "Tap again to clear")
                    EffortPicker(value: Binding(get: { s.wrappedValue.effort }, set: { s.wrappedValue.effort = $0 == s.wrappedValue.effort ? nil : $0 }), tint: .lifting)
                }
                .cardBox()
                VStack(spacing: 0) {
                    DatePicker("Started", selection: Binding(get: { s.wrappedValue.start }, set: { new in
                        // Moves the whole session, so it stays as long as it was.
                        let by = new.timeIntervalSince(s.wrappedValue.start)
                        s.wrappedValue.start = new; s.wrappedValue.end = s.wrappedValue.end?.addingTimeInterval(by)
                    }), in: ...Date.now).frame(minHeight: 48)
                    Divider()
                    Stepper("Lasted \(Duration.seconds(s.wrappedValue.length).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))", value: Binding(get: { (s.wrappedValue.length / 300).rounded() * 5 }, set: { s.wrappedValue.end = s.wrappedValue.start.addingTimeInterval($0 * 60) }), in: 0...600, step: 5).frame(minHeight: 48)
                }
                .cardBox()
                ForEach(s.blocks) { b in
                    BlockEditor(block: b) { withAnimation(.snappy) { s.wrappedValue.blocks.removeAll { $0.id == b.wrappedValue.id } } }
                }
                Button { adds = true } label: { Label("Add an Exercise", systemImage: "plus") }.buttonStyle(WideStyle(tint: .lifting))
            }
        }
        .tint(.lifting)
        .task { if session == nil { session = model.session(id) } }
        .onDisappear(perform: save)
        // Typing over a number replaces it, so nobody has to rub out the old one first.
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { n in if let f = n.object as? UITextField, f.keyboardType != .default { DispatchQueue.main.async { f.selectAll(nil) } } }
        .toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }.fontWeight(.semibold) } }
        .sheet(isPresented: $adds) { ExercisePicker(many: true) { all in for e in all { session?.blocks.append(Block(exercise: e, lifts: [Lift(reps: e.kind == .time || e.kind == .distance ? 1 : 8, seconds: e.kind == .time ? 30 : nil, meters: e.kind == .distance ? 20 : nil, done: session?.end)])) }; adds = false }.own() }
    }

    private func save() {
        guard var s = session, let old = model.session(id) else { return }
        s.blocks.removeAll { $0.lifts.isEmpty }
        if s.name.trimmingCharacters(in: .whitespaces).isEmpty { s.name = old.name }
        if s != old { model.save(s) }
    }
}

private struct BlockEditor: View {
    @Binding var block: Block
    var remove: () -> Void

    var body: some View {
        let kind = block.exercise.kind
        VStack(spacing: 10) {
            HStack {
                Text(block.exercise.name).font(.headline)
                Spacer()
                Menu { Button("Remove", systemImage: "trash", role: .destructive, action: remove) } label: { Image(systemName: "ellipsis").font(.headline).foregroundStyle(.secondary).frame(width: 44, height: 34).contentShape(.rect).accessibilityLabel("More for \(block.exercise.name)") }
            }
            ForEach($block.lifts) { l in
                let i = block.lifts.firstIndex { $0.id == l.wrappedValue.id } ?? 0
                HStack(spacing: 10) {
                    Menu {
                        Picker("Kind", selection: l.kind) { Text("Working set").tag(Lift.Kind.working); Text("Warm-up").tag(Lift.Kind.warmUp); Text("To failure").tag(Lift.Kind.failed); Text("Drop set").tag(Lift.Kind.drop) }
                    } label: { SetMark(lift: l.wrappedValue, number: block.number(i)) }
                    if kind == .time { NumberBox(value: Binding(get: { l.wrappedValue.seconds ?? 0 }, set: { l.wrappedValue.seconds = $0 }), unit: "sec", whole: true) } else {
                        NumberBox(value: Binding(get: { Show.kilos ? l.wrappedValue.kilograms : l.wrappedValue.kilograms * Show.pounds }, set: { l.wrappedValue.kilograms = Show.kilograms($0) }), unit: kind == .bodyweight ? "+ \(Show.weightName)" : kind == .assisted ? "− \(Show.weightName)" : Show.weightName)
                        if kind == .distance { NumberBox(value: Binding(get: { Double(Show.stretchOnly(l.wrappedValue.meters ?? 0)) ?? 0 }, set: { l.wrappedValue.meters = Show.stretched($0) }), unit: Show.stretchName, whole: true) } else { NumberBox(value: Binding(get: { Double(l.wrappedValue.reps) }, set: { l.wrappedValue.reps = Int($0) }), unit: "reps", whole: true) }
                    }
                    Button("Remove Set", systemImage: "minus.circle.fill") { withAnimation(.snappy) { block.lifts.removeAll { $0.id == l.wrappedValue.id } } }.labelStyle(.iconOnly).font(.title3).foregroundStyle(.tertiary).frame(width: 34, height: 44).contentShape(.rect)
                }
            }
            Button { withAnimation(.snappy) { var l = block.lifts.last ?? Lift(reps: 8); l.id = UUID(); block.lifts.append(l) } } label: { Label("Add a Set", systemImage: "plus").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 40).contentShape(.rect) }.buttonStyle(Press()).foregroundStyle(Color.lifting)
        }
        .cardBox()
    }
}

/// A number you can type over, with its unit beside it.
private struct NumberBox: View {
    @Binding var value: Double
    var unit: String
    var whole = false
    @State private var text = ""
    @FocusState private var typing: Bool

    var body: some View {
        HStack(spacing: 5) {
            TextField("0", text: $text).keyboardType(whole ? .numberPad : .decimalPad).multilineTextAlignment(.trailing).font(.body.weight(.semibold)).monospacedDigit().focused($typing)
            Text(unit).font(.footnote).foregroundStyle(.secondary).fixedSize()
        }
        .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 44).background(Color.well, in: .rect(cornerRadius: 12))
        .contentShape(.rect).onTapGesture { typing = true }
        .onAppear(perform: write)
        .onChange(of: value) { if !typing { write() } }
        .onChange(of: typing) { if !typing { write() } }
        .onChange(of: text) {
            guard typing else { return }
            let n = Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
            value = min(whole ? 9999 : 2000, max(0, whole ? n.rounded() : n))
        }
        .accessibilityElement(children: .combine)
    }

    private func write() { text = value.formatted(.number.precision(.fractionLength(0...(whole ? 0 : 2))).grouping(.never)) }
}
