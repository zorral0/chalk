import Foundation

// What the phone and the watch both need to know while a session goes on.

extension GymSession {
    /// A set to do, by its place.
    public struct Turn: Codable, Hashable, Sendable {
        public var block, lift: Int
        /// Whether there's a rest before it.
        public var rests: Bool
        public init(block: Int, lift: Int, rests: Bool = false) { self.block = block; self.lift = lift; self.rests = rests }
    }

    /// The next one to do in a block. A set that was passed over counts as left out, unless nothing comes after it.
    public func open(in block: Int) -> Int? {
        guard blocks.indices.contains(block) else { return nil }
        let l = blocks[block].lifts, last = l.lastIndex { $0.done != nil } ?? -1
        return l.indices.first { $0 > last && l[$0].done == nil } ?? l.firstIndex { $0.done == nil }
    }

    /// Blocks done in turn with this one, itself included.
    public func partners(of block: Int) -> [Int] {
        guard blocks.indices.contains(block), let g = blocks[block].group else { return [block] }
        return blocks.indices.filter { blocks[$0].group == g }
    }

    /// What comes after a set in this block. A drop follows at once. Exercises done in turn go round without resting until the last one,
    /// and then the rest comes. After that it's the next thing with something left, further down first.
    public func turn(after block: Int) -> Turn? {
        guard blocks.indices.contains(block) else { return firstOpen() }
        if let n = open(in: block), blocks[block].lifts[n].kind == .drop { return Turn(block: block, lift: n) }
        let round = partners(of: block)
        if round.count > 1, let me = round.firstIndex(of: block) {
            for (n, b) in (round[(me + 1)...] + round[...me]).enumerated() {
                guard let l = open(in: b) else { continue }
                // Past the last one it starts over, and that's when you rest.
                return Turn(block: b, lift: l, rests: n >= round.count - me - 1)
            }
        } else if let n = open(in: block) { return Turn(block: block, lift: n, rests: true) }
        for b in Array(blocks.indices[(block + 1)...]) + Array(blocks.indices[..<block]) { if let l = open(in: b) { return Turn(block: b, lift: l, rests: true) } }
        return nil
    }

    public func firstOpen() -> Turn? {
        for b in blocks.indices { if let l = open(in: b) { return Turn(block: b, lift: l) } }
        return nil
    }

    /// Numbers for the pairs, in the order they come: 0 for A, 1 for B.
    public var groups: [Int: Int] {
        var out: [Int: Int] = [:]
        for g in blocks.compactMap(\.group) where out[g] == nil { out[g] = out.count }
        return out
    }

    /// Puts two exercises in turn, next to each other. Either one may already be in a round.
    public mutating func pair(_ a: Block.ID, with b: Block.ID) {
        guard a != b, let i = blocks.firstIndex(where: { $0.id == a }), let j = blocks.firstIndex(where: { $0.id == b }) else { return }
        let g = blocks[i].group ?? blocks[j].group ?? (blocks.compactMap(\.group).max() ?? 0) + 1, old = blocks[j].group
        blocks[i].group = g
        for k in blocks.indices where k == j || (old != nil && old != g && blocks[k].group == old) { blocks[k].group = g }
        let mine = blocks.filter { $0.group == g }, at = blocks.firstIndex { $0.group == g } ?? 0
        blocks.removeAll { $0.group == g }
        blocks.insert(contentsOf: mine, at: at)
    }

    /// Takes one out of its round. One left on its own isn't a round.
    public mutating func unpair(_ a: Block.ID) {
        guard let i = blocks.firstIndex(where: { $0.id == a }), let g = blocks[i].group else { return }
        blocks[i].group = nil
        tidyGroups()
        // It goes behind the rest of the round, not in the middle of it.
        if let last = blocks.lastIndex(where: { $0.group == g }), last > i { let b = blocks.remove(at: i); blocks.insert(b, at: last) }
    }

    public mutating func tidyGroups() {
        let count = Dictionary(grouping: blocks.compactMap(\.group)) { $0 }.mapValues(\.count)
        for i in blocks.indices { if let g = blocks[i].group, count[g] == 1 { blocks[i].group = nil } }
    }
}

extension Gym {
    /// A routine laid out as sets to do, each with a target.
    public static func laid(_ r: Routine, isLight: Bool = false, at place: GymPlace, find: (Exercise.ID) -> Exercise?, last: (Exercise.ID) -> [Lift]?) -> [(block: Block, ask: Ask)] {
        r.items.compactMap { item in
            guard let e = find(item.exercise) else { return nil }
            var ask = Ask(item)
            ask.isLight = isLight
            var lifts = targets(e, ask, sets: item.sets, last: last(e.id), at: place)
            if !isLight { for _ in 0..<(item.drops ?? 0) { if let l = lifts.last { lifts.append(drop(after: l, e, at: place)) } } }
            return (Block(exercise: e, lifts: lifts, group: item.group), ask)
        }
    }

    /// Seconds to rest after a set. Warm-ups need less.
    public static func rest(after l: Lift, _ ask: Ask) -> TimeInterval { l.kind == .warmUp ? min(60, ask.rest) : ask.rest }
}

extension Routine {
    /// The routine as you did it today, or nil if that's how it already was.
    /// - Parameter counts: false when the number of sets came from the week of a program, so it isn't yours to keep.
    public func asDone(_ s: GymSession, _ asks: [Block.ID: Ask], counts: Bool = true) -> Routine? {
        var left = items, new = self
        new.items = s.blocks.compactMap { b in
            let sets = b.lifts.count { $0.kind == .working || $0.kind == .failed }, drops = b.lifts.count { $0.kind == .drop }
            guard sets > 0 else { return nil }
            var item: Item
            if let i = left.firstIndex(where: { $0.exercise == b.exercise.id }) {
                item = left.remove(at: i)
                if counts { item.sets = sets; item.drops = drops > 0 ? drops : nil }
            } else {
                let ask = asks[b.id] ?? Ask()
                item = Item(b.exercise.id, sets: sets, reps: ask.low...ask.high, rest: ask.rest)
                item.drops = drops > 0 ? drops : nil
            }
            if let ask = asks[b.id] { item.rest = ask.rest }
            item.group = b.group
            return item
        }
        guard !new.items.isEmpty, !new.same(as: self) else { return nil }
        return new
    }

    /// Group numbers may differ and still mean the same rounds.
    private func same(as o: Routine) -> Bool {
        func plain(_ r: Routine) -> [Item] {
            var seen: [Int: Int] = [:]
            return r.items.map { var i = $0; i.id = UUID(uuid: UUID_NULL); i.drops = (i.drops ?? 0) > 0 ? i.drops : nil; if let g = i.group { seen[g] = seen[g] ?? seen.count; i.group = seen[g] }; return i }
        }
        return plain(self) == plain(o)
    }

    /// What's different, in a few words: "Leg Press added", "4 sets of Squat".
    public func changes(to new: Routine, name: (Exercise.ID) -> String) -> [String] {
        let old = Dictionary(grouping: items, by: \.exercise), now = Dictionary(grouping: new.items, by: \.exercise)
        var out: [String] = []
        for i in new.items where old[i.exercise] == nil { out.append("\(name(i.exercise)) is new") }
        for i in items where now[i.exercise] == nil { out.append("\(name(i.exercise)) is gone") }
        for i in new.items { if let o = old[i.exercise]?.first {
            if o.sets != i.sets { out.append("\(i.sets) \(i.sets == 1 ? "set" : "sets") of \(name(i.exercise)), not \(o.sets)") }
            if (o.drops ?? 0) != (i.drops ?? 0) { out.append((i.drops ?? 0) > 0 ? "A drop set after \(name(i.exercise))" : "No drop set after \(name(i.exercise))") }
            if o.rest != i.rest { out.append("Rest for \(name(i.exercise))") }
        } }
        if out.isEmpty { out.append(items.map(\.exercise) != new.items.map(\.exercise) ? "The order" : "What’s done in turn") }
        return out
    }
}
