import ChalkCore
import SwiftUI

/// The gyms you go to, with what each has, so weights and exercises always exist where you are.
struct GymPlacesPage: View {
    @Environment(AppModel.self) private var model
    @State private var open: Place?
    private struct Place: Identifiable { var gym: GymPlace; var id: UUID { gym.id } }

    var body: some View {
        Page(title: "Your Gyms", detail: "What each one has") {
            if !model.you.gyms.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(model.you.gyms.enumerated()), id: \.element.id) { i, g in
                        if i > 0 { Divider().padding(.leading, 56) }
                        let on = model.place.id == g.id
                        HStack(spacing: 12) {
                            Button { withAnimation(.snappy) { model.gym.go(to: g.id) } } label: { Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(on ? Color.lifting : Color(.tertiaryLabel)).frame(width: 28, height: 44).contentShape(.rect) }.buttonStyle(Press()).accessibilityLabel(on ? "You’re at \(g.name)" : "Use \(g.name)")
                            Button { open = Place(gym: g) } label: { HStack { VStack(alignment: .leading, spacing: 1) { Text(g.name).font(.body.weight(.semibold)); Text(words(g)).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }; Spacer(); Chevron() }.contentShape(.rect) }.buttonStyle(Press())
                        }
                        .padding(.horizontal, 16).padding(.vertical, 8)
                    }
                }
                .background(Color.card, in: .rect(cornerRadius: 22))
            } else {
                Text("For now it takes a gym with everything, \(Show.kilos ? "plates from 1.25 to 25 kg" : "plates from 2.5 to 45 lb") and dumbbells that go up by \(Show.kilos ? "2 kg" : "5 lb"). Add yours if it’s different.").font(.subheadline).foregroundStyle(.secondary).cardBox()
            }
            Menu {
                Button("A Full Gym", systemImage: "building.2") { add("My Gym", Set(Gear.allCases)) }
                Button("Dumbbells at Home", systemImage: "house") { add("Home", [.dumbbell, .bench, .none]) }
                Button("A Rack at Home", systemImage: "square.stack.3d.up") { add("Home", [.barbell, .dumbbell, .bench, .pullUpBar, .plate, .none]) }
                Button("A Hotel Gym", systemImage: "bed.double") { add("Hotel", [.dumbbell, .bench, .cable, .none]) }
            } label: { Label("Add a Gym", systemImage: "plus").font(.headline).foregroundStyle(Color.lifting).frame(maxWidth: .infinity, minHeight: 52).background(Color.lifting.opacity(0.13), in: .rect(cornerRadius: 16)).contentShape(.rect) }
            WarmUpCard()
        }
        .tint(.lifting)
        .sheet(item: $open) { p in GymPlacePage(gym: p.gym).own() }
    }

    private func words(_ g: GymPlace) -> String {
        let has = g.gear.subtracting([.none, .other]), all = Set(Gear.allCases).subtracting([.none, .other])
        return has.count >= all.count - 1 ? "Everything" : has.isEmpty ? "Nothing" : Gear.allCases.filter(has.contains).prefix(4).map(\.name).joined(separator: ", ")
    }
    private func add(_ name: String, _ gear: Set<Gear>) {
        var g = GymPlace(name: model.you.gyms.contains { $0.name == name } ? "\(name) \(model.you.gyms.count + 1)" : name, isMetric: Show.kilos)
        g.gear = gear.union([.none, .other])
        if model.you.barWeight != 20 { g.bars[Gear.barbell.rawValue] = Show.kilos ? model.you.barWeight : (model.you.barWeight * Show.pounds / 5).rounded() * 5 }
        model.save(g)
        open = Place(gym: g)
    }
}

/// The lighter sets before the real ones.
private struct WarmUpCard: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 6) {
            CardTitle(title: "Warm-up sets", detail: "Of the first set’s weight")
            ForEach(model.you.warmUps.indices, id: \.self) { i in
                HStack(spacing: 10) {
                    Menu { Picker("Share", selection: share(i)) { ForEach(Array(stride(from: 20, through: 95, by: 5)), id: \.self) { Text("\($0)%").tag($0) } } } label: { value("\(share(i).wrappedValue)%") }
                    Text("×").foregroundStyle(.secondary)
                    Menu { Picker("Reps", selection: reps(i)) { ForEach(1...15, id: \.self) { Text("\($0)").tag($0) } } } label: { value(Show.count(reps(i).wrappedValue, "rep")) }
                    Spacer()
                    Button("Remove", systemImage: "minus.circle.fill") { withAnimation(.snappy) { _ = model.you.warmUps.remove(at: i) } }.labelStyle(.iconOnly).font(.title3).foregroundStyle(.tertiary).frame(width: 40, height: 44).contentShape(.rect)
                }
            }
            if model.you.warmUps.count < 6 { Button { withAnimation(.snappy) { let last = model.you.warmUps.last; model.you.warmUps.append(.init(min(0.95, (last?.share ?? 0.3) + 0.1), max(1, (last?.reps ?? 9) - 1))) } } label: { Label("Add One", systemImage: "plus").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 40).contentShape(.rect) }.foregroundStyle(Color.lifting).buttonStyle(Press()) }
            Text("Rounded to what your gym can load, and never less than the empty bar.").font(.footnote).foregroundStyle(.secondary)
        }
        .monospacedDigit().cardBox()
    }
    private func value(_ t: String) -> some View { Text(t).font(.body.weight(.semibold)).foregroundStyle(Color.primary).padding(.horizontal, 14).frame(minWidth: 74, minHeight: 40).background(Color.well, in: .rect(cornerRadius: 11)).contentShape(.rect) }
    /// By place, and safe while a row slides away.
    private func share(_ i: Int) -> Binding<Int> { Binding(get: { model.you.warmUps.indices.contains(i) ? Int((model.you.warmUps[i].share * 100).rounded()) : 50 }, set: { if model.you.warmUps.indices.contains(i) { model.you.warmUps[i].share = Double($0) / 100 } }) }
    private func reps(_ i: Int) -> Binding<Int> { Binding(get: { model.you.warmUps.indices.contains(i) ? model.you.warmUps[i].reps : 5 }, set: { if model.you.warmUps.indices.contains(i) { model.you.warmUps[i].reps = $0 } }) }
}

private struct GymPlacePage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var gym: GymPlace
    @State private var asks = false
    @State private var gone = false

    private var unit: String { gym.isMetric ? "kg" : "lb" }

    var body: some View {
        Page(title: gym.name, close: { dismiss() }) {
            Button("Delete", systemImage: "trash") { asks = true }.buttonStyle(RoundStyle())
                .confirmationDialog("Delete this gym?", isPresented: $asks, titleVisibility: .visible) { Button("Delete", role: .destructive) { gone = true; model.you.gyms.removeAll { $0.id == gym.id }; if model.you.gym == gym.id { model.you.gym = model.you.gyms.first?.id }; dismiss() } }
        } inside: {
            TextField("Name", text: $gym.name).font(.headline).padding(.horizontal, 14).frame(height: 50).background(Color.card, in: .rect(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: "What it has", detail: "Tap to change")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                    ForEach(Gear.allCases.filter { ![.none, .other].contains($0) }, id: \.self) { g in
                        let on = gym.gear.contains(g)
                        tile(g.name, on) { if on { gym.gear.remove(g) } else { gym.gear.insert(g) } }
                    }
                }
            }
            .cardBox()
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: "Plates")
                Pills(options: [(true, "Kilograms"), (false, "Pounds")], selection: Binding(get: { gym.isMetric }, set: { m in let new = GymPlace(isMetric: m); (gym.isMetric, gym.plates, gym.dumbbells, gym.stack, gym.heaviestDumbbell, gym.bars) = (m, new.plates, new.dumbbells, new.stack, nil, [:]) }), tint: .lifting)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)], spacing: 8) {
                    ForEach(gym.isMetric ? [25, 20, 15, 10, 5, 2.5, 1.25, 1, 0.5] : [55, 45, 35, 25, 10, 5, 2.5, 1.25, 1], id: \.self) { p in
                        let on = gym.plates.contains(p)
                        tile(p.formatted(), on) { if on { if gym.plates.count > 1 { gym.plates.removeAll { $0 == p } } } else { gym.plates = (gym.plates + [p]).sorted(by: >) } }
                    }
                }
                Text("The smallest plate decides the smallest step: \(((gym.plates.min() ?? 1.25) * 2).formatted()) \(unit) on a bar.").font(.footnote).foregroundStyle(.secondary)
            }
            .cardBox()
            VStack(spacing: 0) {
                pick("Dumbbells go up by", $gym.dumbbells, gym.isMetric ? [1, 2, 2.5, 4, 5] : [2.5, 5, 10])
                Divider()
                HStack { Text("Heaviest dumbbell"); Spacer(); Picker("Heaviest dumbbell", selection: $gym.heaviestDumbbell) { Text("Enough").tag(Double?.none); ForEach(Array(stride(from: gym.dumbbells * 5, through: gym.isMetric ? 60 : 150, by: gym.dumbbells)), id: \.self) { Text("\($0.formatted()) \(unit)").tag(Double?.some($0)) } }.labelsHidden() }.frame(minHeight: 48)
                Divider()
                pick("Machines go up by", $gym.stack, gym.isMetric ? [1.25, 2.5, 5, 7, 10] : [2.5, 5, 10, 15, 20])
            }
            .padding(.horizontal, 16).background(Color.card, in: .rect(cornerRadius: 22))
            let bars = [Gear.barbell, .ezBar, .trapBar, .smith].filter(gym.gear.contains)
            if !bars.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(bars.enumerated()), id: \.element) { i, b in
                        if i > 0 { Divider() }
                        pick(b == .barbell ? "The bar weighs" : b == .smith ? "The Smith bar weighs" : "The \(b == .ezBar ? "EZ" : "trap") bar weighs", Binding(get: { gym.bar(b) }, set: { gym.bars[b.rawValue] = $0 }), gym.isMetric ? [0, 5, 7.5, 10, 12, 15, 20, 25, 30] : [0, 10, 15, 20, 25, 33, 35, 45, 55, 60])
                    }
                }
                .padding(.horizontal, 16).background(Color.card, in: .rect(cornerRadius: 22))
            }
        }
        .monospacedDigit().tint(.lifting)
        .onDisappear { if !gone { if gym.name.trimmingCharacters(in: .whitespaces).isEmpty { gym.name = "My Gym" }; model.save(gym) } }
    }

    private func tile(_ name: String, _ on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(name) { withAnimation(.snappy) { tap() } }.font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(on ? Color.onFill : .secondary).padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 40).background(on ? Color.lifting : .well, in: .rect(cornerRadius: 11)).buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func pick(_ title: String, _ value: Binding<Double>, _ all: [Double]) -> some View {
        HStack { Text(title); Spacer(); Picker(title, selection: value) { ForEach(Array(Set(all + [value.wrappedValue])).sorted(), id: \.self) { Text("\($0.formatted()) \(unit)").tag($0) } }.labelsHidden() }.frame(minHeight: 48)
    }
}
