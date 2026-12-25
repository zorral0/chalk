import ChalkCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsPage: View {
    @Environment(AppModel.self) private var model
    @AppStorage("units") private var units = ""
    @AppStorage("weights") private var weights = ""
    @State private var watch = false
    @State private var straps = false
    @State private var shoes = false
    @State private var backup: URL?
    @State private var csv: URL?
    @State private var making: Double?

    var body: some View {
        @Bindable var model = model
        Page(title: "Settings") {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: "Units")
                Pills(options: [("metric", "Kilometers"), ("imperial", "Miles")], selection: Binding(get: { Show.metric ? "metric" : "imperial" }, set: { units = $0; Watch.shared.tell() }))
                Pills(options: [("kg", "Kilograms"), ("lb", "Pounds")], selection: Binding(get: { Show.kilos ? "kg" : "lb" }, set: { weights = $0; Watch.shared.tell() }), tint: .lifting)
            }
            .cardBox()

            VStack(alignment: .leading, spacing: 4) {
                CardTitle(title: "You", detail: "For zones and load").padding(.bottom, 4)
                number("Highest heart rate", $model.you.body.highest, 140...220, 1, "bpm") { model.you.measured = true }
                Text(model.you.measured ? "Set by you." : model.you.birthYear == nil ? "A guess. Set the highest you’ve really seen, or turn on Apple Health." : "From your age, or what you’ve really reached if that’s higher. Set it if you know better.").font(.footnote).foregroundStyle(.secondary)
                Divider().padding(.vertical, 4)
                number("Resting heart rate", $model.you.body.resting, 30...100, 1, "bpm") { model.you.byHand.insert("resting") }
                Divider().padding(.vertical, 4)
                HStack { Text("Effort curve"); Spacer(); Picker("Effort curve", selection: Binding(get: { model.you.body.curve }, set: { model.you.body.curve = $0; model.you.byHand.insert("curve") })) { Text("Men").tag(ChalkCore.Body.Curve.men); Text("Women").tag(ChalkCore.Body.Curve.women) }.labelsHidden() }.frame(minHeight: 40)
                Text("Heart rate scoring uses one of two published curves.").font(.footnote).foregroundStyle(.secondary)
            }
            .cardBox()

            VStack(spacing: 0) {
                link("Apple Health", Health.shared.isOn ? "On" : "Off", "heart.fill") { model.modal = .health }
                line; link("Bring In", "Strava, Hevy, Strong", "tray.and.arrow.down.fill") { model.modal = .bring }
                line; link("Apple Watch", !WatchInbox.shared.isPaired ? "None" : WatchInbox.shared.hasWatch ? "Connected" : "Chalk isn’t on it", "applewatch") { watch = true }
                line; link("Heart Rate Strap", model.recorder.strap.chosen?.name ?? "None", "wave.3.right") { straps = true }
                line; link("Gyms and Warm-Ups", model.you.gyms.isEmpty ? "Any gym" : model.place.name, "dumbbell.fill") { model.modal = .gyms }
                line; link("Shoes", model.you.shoes.isEmpty ? "None" : "\(model.you.shoes.filter { !$0.retired }.count)", "shoe.fill") { shoes = true }
            }
            .background(Color.card, in: .rect(cornerRadius: 22))

            VStack(alignment: .leading, spacing: 4) {
                CardTitle(title: "While you train").padding(.bottom, 4)
                Toggle("Say splits and steps out loud", isOn: $model.you.speaks).frame(minHeight: 44)
                Divider()
                Toggle("Ring when a rest is over", isOn: $model.you.restSound).frame(minHeight: 44)
            }
            .cardBox()

            backupCard

            if model.isSample { Button("Leave the Made-Up Runs") { Task { await model.showSample(false) } }.buttonStyle(WideStyle()) } else { Button("Look Around With Made-Up Runs") { Task { await model.showSample(true) } }.buttonStyle(WideStyle()).disabled(model.busy != nil) }
            if let busy = model.busy { Text("\(busy).").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity) }
            Text("Everything stays on this phone. There’s no account, and nothing is sent anywhere. Maps come from Apple.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 12)
        }
        #if DEBUG
        .onAppear { if CommandLine.arguments.contains("--watch") { watch = true } }
        #endif
        .sheet(isPresented: $watch) { WatchPage().own() }.sheet(isPresented: $straps) { StrapPage().own() }.sheet(isPresented: $shoes) { ShoesPage().own() }
        .sheet(item: Binding(get: { csv.map(Made.init) }, set: { csv = $0?.url })) { m in Sharing(items: [m.url]) }
        .sheet(item: Binding(get: { backup.map(Made.init) }, set: { backup = $0?.url })) { m in Sharing(items: [m.url]) { done in if done { UserDefaults.standard.set(Date.now, forKey: "backedUp") } } }
    }

    /// Kept apart from the backup, which notes when the last one was made.
    private struct Made: Identifiable { let url: URL; var id: URL { url } }

    private var backupCard: some View {
        let last = UserDefaults.standard.object(forKey: "backedUp") as? Date, old = last.map { $0.timeIntervalSinceNow < -7 * 86400 } ?? true
        return VStack(alignment: .leading, spacing: 10) {
            CardTitle(title: "Backup", detail: last.map { "Last one \(Show.day($0).replacing("Today", with: "today").replacing("Yesterday", with: "yesterday"))" } ?? "None yet")
            Text(old && !model.isSample && !(model.runs.isEmpty && model.sessions.isEmpty) ? "Your log is only on this phone. Save a copy to Files or iCloud Drive now and then, and it can always be put back." : "One file with every run, session and setting. Bring it back in with Bring In.").font(.subheadline).foregroundStyle(.secondary)
            Button { make() } label: { if let making { ProgressView(value: making).frame(width: 160) } else { Label("Save a Copy", systemImage: "externaldrive.fill") } }.buttonStyle(WideStyle()).disabled(making != nil || model.isSample)
            if !model.sessions.isEmpty { Button { sheet() } label: { Label("Lifting as a Spreadsheet", systemImage: "tablecells").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 40).contentShape(.rect) }.buttonStyle(Press()).foregroundStyle(Color.accentColor) }
        }
        .cardBox()
    }

    /// Every set in rows, for a spreadsheet or another app.
    private func sheet() {
        let url = URL.temporaryDirectory.appending(path: "Chalk Lifting.csv")
        do { try LiftSheet.write(model.sessions).write(to: url, atomically: true, encoding: .utf8); csv = url } catch { model.problem = "The file couldn’t be made. \(error.localizedDescription)" }
    }

    private func make() {
        making = 0
        let lib = model.library, url = URL.temporaryDirectory.appending(path: Backup.name())
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { try? FileManager.default.removeItem(at: url); try Backup.write(lib, to: url) { p in Task { @MainActor in if making != nil { making = p } } } }.value
                backup = url
            } catch { model.problem = "The backup couldn’t be made. \(error.localizedDescription)" }
            making = nil
        }
    }

    private var line: some View { Divider().padding(.leading, 54) }
    private func link(_ name: String, _ detail: String, _ symbol: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { HStack(spacing: 14) { Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(Color.accentColor).frame(width: 26); Text(name); Spacer(); Text(detail).foregroundStyle(.secondary).lineLimit(1); Chevron() }.padding(.horizontal, 16).frame(minHeight: 52).contentShape(.rect) }.buttonStyle(Press())
    }
    private func number(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double, _ unit: String, changed: @escaping () -> Void = {}) -> some View {
        Stepper(value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0; changed() }), in: range, step: step) { HStack { Text(name); Spacer(); Text("\(Int(value.wrappedValue)) \(unit)").font(.body.weight(.semibold)).monospacedDigit() } }.frame(minHeight: 44)
    }
}

/// The system's own share sheet, which says whether anything was done.
struct Sharing: UIViewControllerRepresentable {
    var items: [Any]
    var done: (Bool) -> Void = { _ in }
    func makeUIViewController(context: Context) -> UIActivityViewController { let c = UIActivityViewController(activityItems: items, applicationActivities: nil); c.completionWithItemsHandler = { _, ok, _, _ in done(ok) }; return c }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

struct StrapPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let s = model.recorder.strap
        Page(title: "Heart Rate Strap", detail: "Any Bluetooth strap or armband") {
            if let c = s.chosen {
                HStack(spacing: 14) {
                    Image(systemName: s.state == .connected ? "heart.fill" : "heart").font(.title2).foregroundStyle(Color.beating)
                    VStack(alignment: .leading, spacing: 2) { Text(c.name).font(.headline); Text(s.state == .connected ? model.recorder.rate.map(Show.rate) ?? "Connected" : "Connects by itself when you start").font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
                    Spacer()
                    Button("Forget") { s.forget() }.font(.subheadline.weight(.bold))
                }
                .cardBox()
            }
            switch s.state {
            case .off: Nothing(symbol: "wave.3.right", title: "Bluetooth Is Off", words: "Turn it on in Control Center.").cardBox()
            case .refused: Nothing(symbol: "wave.3.right", title: "Bluetooth Isn’t Allowed", words: "Allow it for Chalk in Settings.").cardBox()
            default:
                VStack(spacing: 0) {
                    ForEach(s.found.filter { $0.id != s.chosen?.id }) { f in Button { s.choose(f) } label: { HStack { Text(f.name).font(.headline); Spacer(); Text("Connect").foregroundStyle(Color.accentColor).font(.subheadline.weight(.bold)) }.padding(16).contentShape(.rect) }.buttonStyle(Press()); Divider() }
                    HStack(spacing: 12) { ProgressView(); Text("Wet the strap and put it on. It shows up here. An Apple Watch never does, since it isn’t a Bluetooth strap.").font(.subheadline).foregroundStyle(.secondary); Spacer(minLength: 0) }.padding(16)
                }
                .background(Color.card, in: .rect(cornerRadius: 22))
            }
        }
        .onAppear { s.look() }.onDisappear { s.stopLooking() }
    }
}

struct ShoesPage: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""

    var body: some View {
        @Bindable var model = model
        Page(title: "Shoes") {
            ForEach($model.you.shoes) { $s in
                let far = s.before + model.runs.filter { $0.shoe == s.id }.reduce(0) { $0 + (model.digests[$1.id]?.distance ?? 0) }, part = far / max(1, s.lasts)
                VStack(alignment: .leading, spacing: 10) {
                    HStack { TextField("Name", text: $s.name).font(.headline); Menu { Button(s.retired ? "Use Again" : "Retire", systemImage: s.retired ? "arrow.uturn.left" : "archivebox") { s.retired.toggle() }; Button("Remove", systemImage: "trash", role: .destructive) { model.you.shoes.removeAll { $0.id == s.id } } } label: { Image(systemName: "ellipsis").foregroundStyle(Color(.secondaryLabel)).frame(width: 40, height: 32).contentShape(.rect) }.accessibilityLabel("Change") }
                    if !s.retired { GeometryReader { b in Capsule().fill(Color.well); Capsule().fill(part > 0.95 ? Color.beating : .running).frame(width: b.size.width * min(1, part)) }.frame(height: 10) }
                    HStack { Text(Show.distance(far, places: 0)); Spacer(); Text(s.retired ? "Retired" : part >= 1 ? "Time for a new pair" : "about \(Show.distance(max(0, s.lasts - far), places: 0)) left").foregroundStyle(.secondary) }.font(.subheadline).monospacedDigit()
                    if !s.retired { Stepper("Lasts \(Show.distance(s.lasts, places: 0))", value: $s.lasts, in: 200_000...2_000_000, step: 50 * Show.unit).font(.subheadline); Stepper("Had \(Show.distance(s.before, places: 0)) before Chalk", value: $s.before, in: 0...3_000_000, step: 10 * Show.unit).font(.subheadline) }
                }
                .cardBox()
            }
            HStack { TextField("New shoes", text: $name).submitLabel(.done).onSubmit(add); Button("Add", action: add).font(.subheadline.weight(.bold)).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty) }.padding(.horizontal, 14).frame(height: 50).background(Color.card, in: .rect(cornerRadius: 14))
            Text("New runs go to the pair you used last. Change it on any run under Edit.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func add() { let n = name.trimmingCharacters(in: .whitespaces); guard !n.isEmpty else { return }; withAnimation { model.you.shoes.append(Shoe(name: n)) }; name = "" }
}

// MARK: Bringing things in

struct BringPage: View {
    @Environment(AppModel.self) private var model
    @State private var picks = false

    var body: some View {
        let b = Bringer.shared
        Page(title: "Bring In") {
            if model.isSample { Text("You’re looking at made-up runs. Leave them in Settings first, then bring in your own.").cardBox() }
            switch b.state {
            case .idle: choices
            case .looking: HStack(spacing: 12) { ProgressView(); Text("Looking inside") }.frame(maxWidth: .infinity, minHeight: 80).cardBox()
            case .asking(let batch, let url): ask(batch, url)
            case .working(let p, let words):
                VStack(alignment: .leading, spacing: 12) { HStack { Text(words).font(.headline); Spacer(); Text("\(Int(p * 100))%").monospacedDigit().foregroundStyle(.secondary) }; ProgressView(value: p); Text("You can close this page. It carries on while the app is open.").font(.subheadline).foregroundStyle(.secondary); Button("Stop Here") { b.cancel() }.buttonStyle(WideStyle()) }.cardBox()
            case .done(let r): done(r)
            case .failed(let why): VStack(spacing: 14) { Nothing(symbol: "exclamationmark.triangle", title: "That Didn’t Work", words: why); Button("Try Another File") { b.reset() }.buttonStyle(WideStyle(filled: true)) }.cardBox()
            }
        }
        .fileImporter(isPresented: $picks, allowedContentTypes: [.zip, .folder, .gzip, .xml, .data]) { r in if case .success(let url) = r { Task { await b.open(url, into: model) } } }
    }

    @ViewBuilder private var choices: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(title: "From Strava")
            ForEach(Array(["On a computer, sign in at strava.com. The phone app can’t do this part.", "Open Settings, then My Account.", "Under “Download your account”, press Get Started, then Request Download. Don’t use the one under “Delete your account”.", "Strava emails you a link, sometimes hours later. Save the ZIP to Files or iCloud Drive, then choose it here."].enumerated()), id: \.offset) { i, s in
                HStack(alignment: .firstTextBaseline, spacing: 12) { Text("\(i + 1)").font(.subheadline.weight(.heavy)).foregroundStyle(Color.accentColor).frame(width: 16); Text(s).font(.subheadline).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .cardBox()
        Button { picks = true } label: { Label("Choose a File", systemImage: "folder.fill") }.buttonStyle(WideStyle(filled: true)).disabled(model.isSample)
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(title: "From Hevy or Strong")
            Text("Both can hand over everything you’ve lifted as one CSV file, from Export in their settings. Choose it here. Weights without a unit are taken as \(Show.kilos ? "kilograms" : "pounds").").font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
        .cardBox()
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(title: "From Apple Health")
            Text("Turning on Apple Health in Settings is easier and keeps up by itself. If you’d rather use a file: in the Health app, tap your picture, then Export All Health Data, and choose the ZIP here.").font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
        .cardBox()
        Text("Also takes GPX, TCX and FIT files from Garmin, Nike and others, a ZIP or folder of them, and Chalk’s own backups. Nothing you already have is written over.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 10)
    }

    private func ask(_ batch: Batch, _ url: URL) -> some View {
        let c = batch.count
        return VStack(alignment: .leading, spacing: 14) {
            Text(batch.isStrava ? "Your Strava export" : batch.isHealth ? "Your Apple Health export" : "Recordings").font(.headline)
            StatStrip(stats: [c.runs > 0 ? Stat(value: "\(c.runs)", name: c.runs == 1 ? "Run" : "Runs", symbol: "figure.run", tint: .running) : nil, c.sessions > 0 ? Stat(value: "\(c.sessions)", name: c.sessions == 1 ? "Gym session" : "Gym sessions", symbol: "dumbbell.fill", tint: .lifting) : nil, c.unsure > 0 ? Stat(value: "\(c.unsure)", name: "Files to look in", symbol: "doc") : nil].compactMap { $0 })
            if let a = c.first, let z = c.last { Text("From \(a.formatted(.dateTime.month(.wide).year())) to \(z.formatted(.dateTime.month(.wide).year())).").font(.subheadline).foregroundStyle(.secondary) }
            if !c.others.isEmpty { Text("Left out, since Chalk is for running and lifting: \(c.others.sorted { $0.value > $1.value }.prefix(4).map { "\($0.key) (\($0.value))" }.joined(separator: ", ")).").font(.subheadline).foregroundStyle(.secondary) }
            if c.doubles > 0 { Text("\(c.doubles.formatted()) \(c.doubles == 1 ? "was" : "were") recorded by two apps at once, so only the better recording comes in.").font(.subheadline).foregroundStyle(.secondary) }
            if batch.isHealth { Text("Only your runs, gym sessions and the heart rate during your runs are kept. Everything else in the file is left alone.").font(.subheadline).foregroundStyle(.secondary) }
            Button("Bring Them In") { Bringer.shared.start(batch, from: url, into: model) }.buttonStyle(WideStyle(filled: true))
            Button("Not Now") { Bringer.shared.dismiss(url) }.buttonStyle(WideStyle())
        }
        .cardBox()
    }

    private func done(_ r: Bringer.Result) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(r.runs + r.sessions > 0 ? "\([r.runs > 0 ? Show.count(r.runs, "run") : nil, r.sessions > 0 ? Show.count(r.sessions, "gym session") : nil].compactMap { $0 }.joined(separator: " and ")) came in" : "Nothing new came in", systemImage: r.runs + r.sessions > 0 ? "checkmark.circle.fill" : "circle").font(.headline).foregroundStyle(r.runs + r.sessions > 0 ? AnyShapeStyle(Color.running) : AnyShapeStyle(.primary))
            if r.already > 0 { Text("\(r.already.formatted()) \(r.already == 1 ? "was" : "were") already here.") }
            if r.twins > 0 { Text("\(r.twins.formatted()) matched a run or session you already have from somewhere else, so \(r.twins == 1 ? "it was" : "they were") left out.") }
            if r.doubles > 0 { Text("\(r.doubles.formatted()) \(r.doubles == 1 ? "was" : "were") recorded by two apps at once, so only the better recording came in.") }
            if r.thrown > 0 { Text("\(r.thrown.formatted()) that you deleted \(r.thrown == 1 ? "stays" : "stay") out.") }
            if r.bare > 0 { Text("\(r.bare.formatted()) came in with only \(r.bare == 1 ? "its" : "their") time and distance, because the recording couldn’t be read.") }
            if !r.others.isEmpty { Text("Left out: \(r.others.sorted { $0.value > $1.value }.prefix(5).map { "\($0.key) (\($0.value))" }.joined(separator: ", ")).") }
            if r.failed > 0 { Text("\(r.failed.formatted()) couldn’t be read.").fontWeight(.semibold); ForEach(r.problems, id: \.self) { Text($0).font(.footnote).foregroundStyle(.secondary) } }
            Button("Done") { Bringer.shared.reset(); model.modal = nil }.buttonStyle(WideStyle(filled: true)).padding(.top, 4)
        }
        .font(.subheadline).cardBox()
    }
}

struct HealthPage: View {
    @Environment(AppModel.self) private var model
    @State private var asks = false

    var body: some View {
        @Bindable var h = Health.shared
        let b = Bringer.shared
        Page(title: "Apple Health") {
            if !Health.available { Text("This device has no Apple Health.").cardBox() } else {
                VStack(alignment: .leading, spacing: 12) {
                    row("figure.run", "Runs and gym sessions from your watch and other apps come in, with route and heart rate.")
                    row("heart.fill", "Your age, resting heart rate and weight set up your zones.")
                    row("square.and.arrow.up", "What you record here goes back, so your rings count it.")
                    if !h.isOn {
                        Text("iOS asks how much to share. Choose “All Recorded Data”, or older runs stay hidden.").font(.subheadline).foregroundStyle(.secondary)
                        Button { on() } label: { if asks { ProgressView().tint(Color.onFill) } else { Text("Turn On") } }.buttonStyle(WideStyle(filled: true)).disabled(asks || model.isSample)
                        if model.isSample { Text("Leave the made-up runs first.").font(.footnote).foregroundStyle(.secondary) }
                    }
                }
                .cardBox()
                if h.isOn {
                    switch b.state {
                    case .looking, .working:
                        VStack(alignment: .leading, spacing: 10) { if case .working(let p, let w) = b.state { Text(w).font(.headline); ProgressView(value: p) } else { HStack { ProgressView(); Text("Looking") } } }.cardBox()
                    case .done(let r):
                        VStack(alignment: .leading, spacing: 8) {
                            Text(r.runs + r.sessions > 0 ? "\(Show.count(r.runs, "run")) and \(Show.count(r.sessions, "gym session")) came in" : "Nothing new to bring in").font(.headline)
                            Text(r.runs + r.sessions == 0 && model.runs.isEmpty ? "If you expected some, iOS may be hiding them. Open the Health app, tap your picture, then Apps and Chalk, and allow Workouts and Workout Routes for all dates." : "New ones come in by themselves when you open Chalk.").font(.subheadline).foregroundStyle(.secondary)
                        }
                        .cardBox()
                    default: EmptyView()
                    }
                    Button { Task { await model.learn(); await b.health(into: model, all: true) } } label: { Label("Look Through Everything Again", systemImage: "arrow.clockwise") }.buttonStyle(WideStyle()).disabled(b.isBusy || model.isSample)
                    Toggle("Save what I record to Apple Health", isOn: $h.saves).cardBox()
                    Button("Turn Off") { h.turnOff() }.buttonStyle(WideStyle())
                }
            }
        }
        .onDisappear { b.reset() }
    }

    private func on() { asks = true; Task { do { try await Health.shared.turnOn(); asks = false; await model.learn(); await Bringer.shared.health(into: model, all: true); model.settleHighest() } catch { asks = false; model.problem = "Apple Health didn’t answer. \(error.localizedDescription)" } } }
    private func row(_ symbol: String, _ words: String) -> some View { HStack(alignment: .firstTextBaseline, spacing: 12) { Image(systemName: symbol).foregroundStyle(Color.accentColor).frame(width: 24); Text(words).fixedSize(horizontal: false, vertical: true) }.font(.subheadline) }
}
