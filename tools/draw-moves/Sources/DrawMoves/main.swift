import AppKit
import ChalkCore
import SwiftUI

// DrawMoves <folder> [names]: start, halfway and end of every movement, or every exercise as a small picture with "icons".
struct Cell: View {
    var e: Exercise
    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 2) { ForEach([0.0, 0.5, 1], id: \.self) { t in if let m = Mover(e, t: t) { Canvas { c, s in m.draw(in: c, size: s, inset: 6) }.frame(width: 150, height: 150).background(Color.card) } } }
            Text((e.move?.rawValue ?? "") + " · " + e.name).font(.system(size: 11)).foregroundStyle(.white)
        }
    }
}

struct Icons: View {
    var all: [Exercise]
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(92)), count: 12), spacing: 8) { ForEach(all) { e in VStack(spacing: 3) { MoveIcon(exercise: e, size: 64); Text(e.name).font(.system(size: 8)).foregroundStyle(.white).lineLimit(1) } } }.padding(10).background(Color.page)
    }
}

@MainActor func save(_ v: some View, _ url: URL) {
    let r = ImageRenderer(content: v); r.scale = 1.4
    guard let i = r.cgImage, let d = NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:]) else { return }
    try? d.write(to: url); print(url.lastPathComponent)
}

MainActor.assumeIsolated {
    for m in Move.allCases { for f in m.scene.faults { print(m.rawValue, f) } }
    for (id, s) in MoveScene.own.sorted(by: { $0.key < $1.key }) { for f in s.faults { print(id, f) } }
    let folder = URL(filePath: CommandLine.arguments[1]), names = Set(CommandLine.arguments.dropFirst(2))
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    if names.contains("icons") { save(Icons(all: Exercise.known), folder.appending(path: "icons.png")) } else {
        let some = Move.allCases.filter { names.isEmpty || names.contains($0.rawValue) }.compactMap { m in Exercise.known.first { $0.move == m && MoveScene.own[$0.id] == nil } } + Exercise.known.filter { names.contains($0.id) }
        for (n, i) in stride(from: 0, to: some.count, by: 15).enumerated() {
            save(Grid(horizontalSpacing: 10, verticalSpacing: 10) { ForEach(Array(stride(from: i, to: min(some.count, i + 15), by: 3)), id: \.self) { a in GridRow { ForEach(some[a..<min(some.count, a + 3, i + 15)]) { Cell(e: $0) } } } }.padding(10).background(Color.page), folder.appending(path: "moves-\(n + 1).png"))
        }
    }
}
