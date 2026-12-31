#if os(macOS)
import SwiftUI
import SwiftData

// Channels (docs/macOS-DESIGN.md §1 — the parity face includes "channels"; §1's
// "build Mac-native, do not port touch idioms"). Preset channels play the ONE UTC
// timeline the pipeline publishes (ChannelSchedule, Rule B8a); user channels keep
// the local ChannelScheduler:
// a proportional EPG with a fixed channel rail, a pinned time ruler, and program
// blocks sized to their real runtimes on a shared time window. The window holds still
// (the proven tvOS/iOS layout — no fragile offset-mirrored 2D frozen-column scroll);
// pointer-native chrome shifts it: Earlier/Later/Now controls (the Mac substitute for
// tvOS focus paging / the iOS swipe-to-page touch idiom §1 says not to port), hover on
// blocks, click to tune in joined-in-progress (#92) with vintage commercial breaks
// woven between programs (#89). User channels (create / right-click-delete) reach
// iOS/Android parity.

struct ChannelsView: View {
    @Environment(AppStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var ctx
    @Query(sort: \UserChannel.createdAt, order: .reverse) private var userChannels: [UserChannel]
    @Query private var playlists: [Playlist]
    @Query private var arrangements: [ChannelArrangement]

    @State private var guide: [GuideChannel] = []
    @State private var showArrange = false
    @State private var playing: ChannelLineup?
    @State private var showCreate = false
    /// The channel just made. An arranged guide puts it last, off the page: go to it.
    @State private var made: String?
    @State private var nowTick = Date()
    /// The visible window's left edge. nil = "live": the window starts at NOW.
    @State private var windowStart: Date?
    @State private var scheduleMissing = false

    private let railW: CGFloat = 152
    private let rowH: CGFloat = 58
    private let windowMinutes: Double = 180
    private let accent = Color(hex: "#FF5C35") ?? .orange   // marquee orange (Brand is iOS-only)

    private var winStart: Date { windowStart ?? nowTick }
    private var winEnd: Date { winStart.addingTimeInterval(windowMinutes * 60) }
    private var isLive: Bool { windowStart == nil }

    var body: some View {
        ScrollViewReader { proxy in
        Group {
            if scheduleMissing {
                ChannelGuideUnavailable { Task { await load() } }
            } else if guide.isEmpty {
                ProgressView("Building the guide…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    controlBar
                    Divider()
                    epg
                }
            }
        }
        .onChange(of: guide.map(\.id)) { _, ids in
            guard let made, ids.contains(made) else { return }
            self.made = nil
            withAnimation { proxy.scrollTo(made, anchor: .center) }
        }
        }
        .navigationTitle("Channels")
        .toolbar {
            ToolbarItem {
                // A TOGGLE, not a button that swaps icons: it shows its state
                // as pressed, and VoiceOver reads it as on or off.
                Toggle(isOn: Binding(get: { store.channelCommercialBreaks },
                                     set: { store.channelCommercialBreaks = $0 })) {
                    Label("Commercial Breaks", systemImage: "tv")
                }
                .toggleStyle(.button)
                .help("Commercial breaks between programs")
            }
            ToolbarItem {
                Button { showArrange = true } label: { Label("Arrange Channels", systemImage: "arrow.up.arrow.down") }
                    .help("Arrange Channels")
                    .disabled(guide.isEmpty)
            }
            ToolbarItem {
                Button { showCreate = true } label: { Label("Create Channel", systemImage: "plus") }
                    .help("Create Channel")
            }
        }
        .task(id: store.dbVersion) { await load() }
        // The now line and the airing highlight move with the clock, on the
        // minute, rather than standing where the guide was first drawn.
        .task {
            while !Task.isCancelled {
                let secs = 60 - Calendar.current.component(.second, from: Date())
                try? await Task.sleep(for: .seconds(max(1, secs)))
                if Task.isCancelled { break }
                nowTick = Date()
            }
        }
        .onChange(of: userChannels.count) { rebuild() }
        .onChange(of: arrangements.first?.modifiedAt) { rebuild() }
        .sheet(isPresented: $showArrange) { ArrangeChannelsSheet(channels: guide) }
        .sheet(item: $playing) { box in
            ChannelPlayer(lineup: box.items, startOffset: box.startOffset)
                .frame(minWidth: 760, minHeight: 480)
        }
        #if DEBUG
        // Harness door: AW_TUNE_CHANNEL=N tunes the guide's Nth channel where
        // it is now (with AW_START_TAB=channels); AW_SURF=N then surfs.
        .task(id: guide.count) {
            guard playing == nil, !guide.isEmpty,
                  let n = Int(ProcessInfo.processInfo.environment["AW_TUNE_CHANNEL"] ?? ""),
                  guide.indices.contains(n) else { return }
            let ch = guide[n], now = Date()
            if let slot = ch.slots.first(where: { $0.contains(now) }) { tune(ch, from: slot) }
        }
        #endif
        .sheet(isPresented: $showCreate, onDismiss: rebuild) { CreateChannelSheet { made = $0 } }
    }

    // MARK: - Window controls

    private var controlBar: some View {
        HStack(spacing: 12) {
            Button { shift(-90) } label: { Image(systemName: "chevron.left") }
                .help("Earlier")
            Text(windowLabel)
                .font(.callout.weight(.semibold).monospacedDigit())
                .frame(minWidth: 210)
            Button { shift(90) } label: { Image(systemName: "chevron.right") }
                .help("Later")
            if !isLive {
                Button("Now") { withAnimation(.easeOut(duration: 0.15)) { windowStart = nil } }
                    .buttonStyle(.bordered).controlSize(.small)
            }
            Spacer()
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    private var windowLabel: String {
        let f = Date.FormatStyle(date: .omitted, time: .shortened)
        return "\(winStart.formatted(f)) – \(winEnd.formatted(f))"
    }

    /// Shift the window, clamped to the broadcast day (anchor → +20h) and never
    /// earlier than the published schedule's first program. Landing within
    /// 5 minutes of NOW snaps back to live mode (the red now-line returns).
    private func shift(_ minutes: Double) {
        let proposed = (windowStart ?? nowTick).addingTimeInterval(minutes * 60)
        let floor = max(ChannelScheduler.dayAnchor(for: nowTick),
                        ChannelSchedule.current?.firstStart ?? .distantPast)
        let ceiling = nowTick.addingTimeInterval(20 * 3600)
        let clamped = min(max(proposed, floor), ceiling)
        withAnimation(.easeOut(duration: 0.15)) {
            windowStart = abs(clamped.timeIntervalSince(nowTick)) < 300 ? nil : clamped
        }
    }

    // MARK: - The proportional guide (fixed rail + pinned ruler + runtime-sized blocks)

    private var epg: some View {
        GeometryReader { geo in
            let timelineW = max(280, geo.size.width - railW - 24)
            let ppm = timelineW / windowMinutes
            ScrollView(.vertical) {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Section {
                        rows(ppm: ppm, timelineW: timelineW)
                    } header: {
                        ruler(timelineW: timelineW)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 24)
            }
        }
    }

    private func ruler(timelineW: CGFloat) -> some View {
        // Labels sit on the :00 and :30 marks, as a guide's do. The window starts
        // at the current minute when live, so equal half-hour cells from there
        // read "4:38, 5:08, 5:38" (Mac loop, 2026-09-27). The first label is
        // NOW (or the window's own start); a mark too close to it is skipped.
        let ppm = timelineW / CGFloat(windowMinutes)
        let cal = Calendar.current
        var marks: [Date] = []
        if let hour = cal.dateInterval(of: .hour, for: winStart)?.start {
            var t = hour
            while t < winEnd {
                let x = t.timeIntervalSince(winStart) * Double(ppm) / 60
                if x >= 64 && x <= Double(timelineW) - 64 { marks.append(t) }   // clear of NOW and of the edge
                t = t.addingTimeInterval(1800)
            }
        }
        return ZStack(alignment: .topLeading) {
            Color.clear.frame(width: railW + timelineW, height: 28)
            tick(isLive ? "NOW" : winStart.formatted(date: .omitted, time: .shortened),
                 highlighted: isLive)
                .offset(x: railW)
            ForEach(marks, id: \.self) { m in
                tick(m.formatted(date: .omitted, time: .shortened), highlighted: false)
                    .offset(x: railW + CGFloat(m.timeIntervalSince(winStart) / 60) * ppm)
            }
        }
        .frame(height: 28)
        .clipped()
        .background(Color(nsColor: .underPageBackgroundColor))   // pinned header occludes rows beneath
    }

    private func tick(_ label: String, highlighted: Bool) -> some View {
        Text(label)
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(highlighted ? accent : .secondary)
            .padding(.leading, 4)
            .frame(height: 28)
            .overlay(alignment: .leading) {
                Rectangle().fill(.secondary.opacity(0.25)).frame(width: 1)
            }
    }

    @ViewBuilder
    private func rows(ppm: CGFloat, timelineW: CGFloat) -> some View {
        ForEach(guide) { ch in
            HStack(spacing: 0) {
                railCell(ch)
                timeline(ch, ppm: ppm, timelineW: timelineW)
            }
            .frame(height: rowH)
            Divider()
        }
        // One red now-line across every row, only when NOW is in the window.
        .overlay(alignment: .topLeading) {
            if nowTick >= winStart && nowTick < winEnd {
                Rectangle()
                    .fill(accent.opacity(0.85))
                    .frame(width: 2)
                    .offset(x: railW + CGFloat(nowTick.timeIntervalSince(winStart) / 60) * ppm)
                    .allowsHitTesting(false)
            }
        }
    }

    private func railCell(_ ch: GuideChannel) -> some View {
        HStack(spacing: 8) {
            Image(systemName: ch.icon)
                .font(.subheadline).foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(ch.accent.gradient, in: .rect(cornerRadius: 6))
            Text(ch.title)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(2).foregroundStyle(.primary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(width: railW, height: rowH, alignment: .leading)
        .contextMenu {
            if ch.id.hasPrefix("user-") {
                Button("Delete Channel", role: .destructive) { deleteUserChannel(ch.id) }
            }
        }
    }

    private func timeline(_ ch: GuideChannel, ppm: CGFloat, timelineW: CGFloat) -> some View {
        HStack(spacing: 2) {
            if ch.slots.isEmpty, ch.id.hasPrefix("user-") {
                Text("Nothing to play")
                    .font(.caption).foregroundStyle(.secondary).padding(.leading, 9)
            }
            ForEach(GuideChannel.blocks(ch.slots, from: winStart, to: winEnd,
                                        pointsPerMinute: ppm, spacing: 2, minWidth: 8)) { block in
                programBlock(block.slot, channel: ch, width: block.width, airing: block.slot.contains(nowTick))
                    .padding(.leading, block.lead)
            }
            Spacer(minLength: 0)
        }
        .frame(width: timelineW, height: rowH, alignment: .leading)
        .clipped()
    }

    private func programBlock(_ slot: ScheduledProgram, channel: GuideChannel,
                              width: CGFloat, airing: Bool) -> some View {
        Button { tune(channel, from: slot) } label: {
            // A block too narrow for words draws none (macOS-DESIGN §B8a, the
            // iPhone's §2.5c): a five-minute cartoon broke into "1: 0…". Its
            // title is the hover tag and the accessibility label.
            VStack(alignment: .leading, spacing: 2) {
                if width >= 48 {
                    Text(slot.item.title)
                        .font(.caption.weight(airing ? .bold : .medium))
                        .lineLimit(2)
                        .foregroundStyle(.primary)
                }
                Spacer(minLength: 0)
                if width >= 80 {
                    Text(slot.start, style: .time)
                        .font(.caption2.monospacedDigit())
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, width >= 48 ? 7 : 0).padding(.vertical, 5)
            .frame(width: width, height: rowH - 8, alignment: .topLeading)
            // Neutral; the channel's color is the bar (tvOS-DESIGN §9.1b).
            .background(airing ? AnyShapeStyle(.quaternary) : AnyShapeStyle(Color(nsColor: .controlBackgroundColor)))
            .overlay(alignment: .leading) {
                if airing { Rectangle().fill(channel.accent).frame(width: 3) }
            }
            .clipShape(.rect(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(slot.item.title) · \(slot.start.formatted(date: .omitted, time: .shortened))")
        .filmContextMenu(slot.item)   // the poster's menu: a program is a film
        .accessibilityLabel("\(slot.item.title), \(slot.start.formatted(date: .omitted, time: .shortened))")
    }

    // MARK: - build the guide (mirrors the iOS/tvOS rebuild)

    private func load() async {
        scheduleMissing = false
        scheduleMissing = await ChannelSchedule.load() == nil
        rebuild()
    }

    private func rebuild() {
        nowTick = Date()
        let now = nowTick
        var out: [GuideChannel] = []
        var number = 2
        out += UserChannelLineup.guide(userChannels, store: store, playlists: playlists, now: now)
        number += out.count
        if let file = ChannelSchedule.current {
            out += ChannelSchedule.guide(file, store: store, firstNumber: number, now: now)
        }
        guide = GuideChannel.arranged(out, by: arrangements.first?.ids ?? [])
    }

    private func playable(_ items: [Catalog.Item]) -> [Catalog.Item] {
        items.filter { $0.videoURLParsed != nil }
    }

    // MARK: - tune in

    private func tune(_ channel: GuideChannel, from slot: ScheduledProgram) {
        let programs = channel.slots.drop { $0.id != slot.id }.map(\.item)
        let now = Date()
        let offset = slot.contains(now) ? max(0, now.timeIntervalSince(slot.start)) : 0
        let lineup = ChannelLineup(items: weaveCommercials(into: Array(programs)), startOffset: offset,
                                   channelID: channel.id)
        // A channel is the window root, like a film (§B8b, §B2a) — not a sheet.
        if let index = guide.firstIndex(where: { $0.id == channel.id }) {
            router.nowPlayingChannel = ChannelTuneIn(channels: guide, index: index, lineup: lineup,
                                                     weave: weaveCommercials(into:))
        } else {
            playing = lineup
        }
    }

    /// #89: drop a vintage PD commercial between programs (gated by the setting).
    private func weaveCommercials(into programs: [Catalog.Item]) -> [Catalog.Item] {
        guard store.channelCommercialBreaks, programs.count > 1 else { return programs }
        let ads = store.randomCommercials(limit: 60).filter { $0.videoURLParsed != nil }
        guard !ads.isEmpty else { return programs }
        var out: [Catalog.Item] = []
        out.reserveCapacity(programs.count * 2)
        for (i, program) in programs.enumerated() {
            out.append(program)
            if i < programs.count - 1 { out.append(ads[i % ads.count]) }
        }
        return out
    }

    private func deleteUserChannel(_ guideID: String) {
        let id = guideID.replacingOccurrences(of: "user-", with: "")
        guard let uc = userChannels.first(where: { $0.id == id }) else { return }
        ctx.delete(uc)
        // Tombstone so the deletion propagates on CloudKit pull instead of resurrecting
        // (documented keying "ch:<id>"; the foreground/sign-in sync triggers push it).
        ctx.insert(Tombstone(key: "ch:\(id)"))
        try? ctx.save()
        rebuild()
    }
}

// Channel lineup box (live TV: no resume, no Watched pollution). The iOS/tvOS twins
// are platform-guarded, so this macOS definition never collides.
struct ChannelLineup: Identifiable {
    let id = UUID()
    let items: [Catalog.Item]
    var startOffset: TimeInterval = 0
    /// The guide channel this came from; nil lineups (Party Play, Cartoons)
    /// cannot be surfed.
    var channelID: String? = nil
}

// MARK: - A tuned channel (macOS-DESIGN §B8b)
//
// Owner, of the first build: "It hardly seems native or well designed to me."
// That build was a sheet over the guide with the iPad's capsule over the
// picture. Now the channel is the window root like a film (§B2a): the title bar
// names the channel and, as its subtitle, the program; Previous / Next Channel
// are Mail's pair of chevrons in the toolbar; bare up/down and Controls ▸
// Previous / Next Channel (⇧⌘↑ / ⇧⌘↓) do the same; nothing covers the picture.

struct ChannelTuneIn {
    let channels: [GuideChannel]
    let index: Int
    let lineup: ChannelLineup
    let weave: ([Catalog.Item]) -> [Catalog.Item]
}

struct ChannelWindowPlayer: View {
    @Environment(AppRouter.self) private var router
    let channels: [GuideChannel]
    let weave: ([Catalog.Item]) -> [Catalog.Item]
    @State private var index: Int
    @State private var lineup: ChannelLineup
    @State private var program: Catalog.Item?
    @State private var showInfo = false

    init(tune: ChannelTuneIn) {
        channels = tune.channels
        weave = tune.weave
        _index = State(initialValue: tune.index)
        _lineup = State(initialValue: tune.lineup)
    }

    var body: some View {
        NavigationStack {
            ChannelPlayer(lineup: lineup.items, startOffset: lineup.startOffset,
                          ownChrome: false, onNow: { program = $0 })
                .id(lineup.id)
                .navigationTitle(channels[index].title)
                .navigationSubtitle(program?.title ?? "")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { router.nowPlayingChannel = nil } label: { Image(systemName: "xmark") }
                            .keyboardShortcut(.cancelAction).help("Close")
                    }
                    ToolbarItem(placement: .navigation) {
                        ControlGroup {
                            Button { surf(-1) } label: {
                                Label("Previous Channel", systemImage: "chevron.up")
                            }
                            .help("Previous Channel (↑)")
                            Button { surf(1) } label: {
                                Label("Next Channel", systemImage: "chevron.down")
                            }
                            .help("Next Channel (↓)")
                        }
                    }
                    ToolbarItem {
                        Button { showInfo.toggle() } label: { Label("What's On", systemImage: "info.circle") }
                            .help("What's On (⌘I)")
                            .disabled(program?.displaySynopsis == nil)
                            .popover(isPresented: $showInfo, arrowEdge: .bottom) { whatsOn }
                    }
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ArrowKeyMonitor { surf($0) })
        .focusedSceneValue(\.channelSurfing, ChannelSurfing(
            previous: { surf(-1) }, next: { surf(1) },
            whatsOn: program?.displaySynopsis == nil ? nil : { showInfo.toggle() }))
        #if DEBUG
        .task {
            let n = Int(ProcessInfo.processInfo.environment["AW_SURF"] ?? "") ?? 0
            for _ in 0..<n {
                try? await Task.sleep(for: .seconds(8))
                surf(1)
            }
        }
        #endif
    }

    /// What is on (§B8b): the program's synopsis and where it came from.
    @ViewBuilder private var whatsOn: some View {
        if let program, let text = program.displaySynopsis {
            VStack(alignment: .leading, spacing: 8) {
                Text(program.title).font(.headline)
                ScrollView {
                    Text(text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 220)
                .fixedSize(horizontal: false, vertical: true)
                if let source = program.synopsisProvenance {
                    Text(source).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding()
            .frame(width: 340)
        }
    }

    private func surf(_ step: Int) {
        guard let hop = GuideChannel.surf(channels, from: index, step: step) else { return }
        index = hop.index
        program = hop.programs.first
        lineup = ChannelLineup(items: weave(hop.programs), startOffset: hop.offset,
                               channelID: channels[hop.index].id)
    }
}

/// Bare up/down in the window this view is in: -1 for up, +1 for down.
/// A local monitor sees the key before the first responder does, so AVKit's
/// player view cannot take it first (the same reason the Studio's scroll
/// uses one, Decision 135). Only unmodified arrows, only in this window.
private struct ArrowKeyMonitor: NSViewRepresentable {
    let onStep: (Int) -> Void

    func makeNSView(context: Context) -> MonitorView { MonitorView(onStep: onStep) }
    func updateNSView(_ view: MonitorView, context: Context) { view.onStep = onStep }
    static func dismantleNSView(_ view: MonitorView, coordinator: ()) { view.stop() }

    final class MonitorView: NSView {
        var onStep: (Int) -> Void
        private var monitor: Any?
        init(onStep: @escaping (Int) -> Void) {
            self.onStep = onStep
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, event.window === self.window,
                      event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
                else { return event }
                switch event.keyCode {
                case 126: self.onStep(-1); return nil   // up
                case 125: self.onStep(1); return nil    // down
                default: return event
                }
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}

// MARK: - Create a channel (native macOS Form sheet)

private struct CreateChannelSheet: View {
    let onCreate: (String) -> Void
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var genre: String?
    @State private var type: String?
    @State private var decade: Int?
    @State private var playlistID: String?
    @Query(sort: \Playlist.name) private var playlists: [Playlist]

    private let genres = ["Drama", "Comedy", "Crime", "Thriller", "Romance",
                          "Action", "Horror", "Mystery", "Western", "Documentary",
                          "Adventure", "War", "Fantasy", "Family", "Music", "Science Fiction"]
    private let types = ["feature-film", "animation", "silent-film",
                         "short-film", "newsreel", "documentary"]
    private let decades = [1900, 1910, 1920, 1930, 1940, 1950, 1960, 1970, 1980, 1990, 2000, 2010]

    private func typeLabel(_ t: String) -> String {
        ContentType.label(t)
    }
    private var autoName: String {
        if let pid = playlistID, let list = playlists.first(where: { $0.id == pid }) { return list.name }
        let parts = [decade.map { "\(String($0))s" }, genre, type.map(typeLabel)].compactMap { $0 }
        return parts.isEmpty ? "My Channel" : parts.joined(separator: " ")
    }
    private var canSave: Bool {
        UserChannel.canCreate(genre: genre, contentType: type, decade: decade, playlistID: playlistID)
    }

    var body: some View {
        VStack(spacing: 0) {
            // The sheet opened on "Filters" with nothing saying what it made.
            Text("Create a Channel").font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding([.horizontal, .top], 20)
            Form {
                if !playlists.isEmpty {
                    Section {
                        Picker("Plays", selection: $playlistID) {
                            Text("Titles That Match").tag(String?.none)
                            ForEach(playlists) { Text($0.name).tag(String?.some($0.id)) }
                        }
                    }
                }
                if playlistID == nil {
                Section("Filters") {
                    Picker("Genre", selection: $genre) {
                        Text("Any").tag(String?.none)
                        ForEach(genres, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    Picker("Type", selection: $type) {
                        Text("Any").tag(String?.none)
                        ForEach(types, id: \.self) { Text(typeLabel($0)).tag(String?.some($0)) }
                    }
                    Picker("Era", selection: $decade) {
                        Text("Any").tag(Int?.none)
                        ForEach(decades, id: \.self) { Text(verbatim: "\($0)s").tag(Int?.some($0)) }
                    }
                }
                }
                Section("Name") {
                    TextField(autoName, text: $name)
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                // A refusal says why: Create was greyed with no reason.
                if !canSave {
                    Text("Choose at least one filter.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)   // Esc closes the sheet
                Button("Create") { create() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
            .padding(12)
        }
        .frame(width: 440, height: 380)
    }

    private func create() {
        let n = name.trimmingCharacters(in: .whitespaces)
        let fromList = playlistID != nil
        let channel = UserChannel(name: n.isEmpty ? autoName : n,
                               genre: fromList ? nil : genre,
                               contentType: fromList ? nil : type,
                               decade: fromList ? nil : decade,
                               playlistID: playlistID)
        ctx.insert(channel)
        try? ctx.save()
        onCreate("user-\(channel.id)")
        SyncNudge.nudge(ctx)
        dismiss()
    }
}

// MARK: - Arrange channels (macOS-DESIGN B8, a list you drag)

private struct ArrangeChannelsSheet: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [GuideChannel]

    init(channels: [GuideChannel]) { _rows = State(initialValue: channels) }

    var body: some View {
        VStack(spacing: 0) {
            Text("Arrange Channels").font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding([.horizontal, .top], 20)
            List {
                ForEach(rows) { ch in
                    Label {
                        Text(ch.title)
                    } icon: {
                        Image(systemName: ch.icon)
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(ch.accent.gradient, in: .rect(cornerRadius: 5))
                    }
                }
                .onMove { rows.move(fromOffsets: $0, toOffset: $1) }
            }
            Divider()
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Done") {
                    ChannelArrangement.save(rows.map(\.id), in: ctx)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 360, height: 520)
    }
}

#if DEBUG && SHOTS
// The screenshot copy's Gallery opens these; the views stay private to the app.
@MainActor func shotsCreateChannelMac() -> some View { CreateChannelSheet { _ in } }
@MainActor func shotsArrangeChannelsMac(_ channels: [GuideChannel]) -> some View { ArrangeChannelsSheet(channels: channels) }
#endif

#endif
