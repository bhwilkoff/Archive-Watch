#if os(iOS)
import SwiftUI
import SwiftData

// Channels (PARITY §5) — the touch guide for the tvOS EPG, reworked 2026-06-12
// as a TRUE TV-listing grid (owner: "a series of tiles rather than the true
// grid that is essential for it to feel like you are looking at a tv listing").
// Preset channels play the ONE UTC timeline the pipeline publishes
// (ChannelSchedule, iOS-DESIGN §8.6); user channels keep ChannelScheduler. Anatomy mirrors tvOS's proportional EPG: a pinned
// time ruler, a fixed channel rail, and program blocks sized to their real
// runtimes on a shared time window — vertical scrolling only (the reliable
// axis), with the window shifted by chevrons or a horizontal swipe (the touch
// substitute for tvOS's fixed now→+3h window). Tap a block to tune in
// joined-in-progress (#92) with vintage commercial breaks woven between
// programs (#89); tap a channel's rail for its full-day schedule.

struct ChannelsRoute: Hashable {}

struct ChannelsView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.modelContext) private var ctx
    @Environment(\.horizontalSizeClass) private var hSize
    @Query(sort: \UserChannel.createdAt, order: .reverse) private var userChannels: [UserChannel]
    @Query private var playlists: [Playlist]
    @Query private var arrangements: [ChannelArrangement]
    @State private var guide: [GuideChannel] = []
    @State private var builtAt = Date()
    @State private var playing: ChannelLineup?
    @State private var showCreate = false
    /// The channel just made. An arranged guide puts it last, off the page: go to it.
    @State private var made: String?
    @State private var showArrange = false
    @State private var deletingChannel: GuideChannel?
    /// The guide window's left edge. nil = "live": the window starts at NOW.
    @State private var windowStart: Date?
    @State private var scheduleMissing = false
    /// iOS-DESIGN §2.5c: a phone opens on the On Now list; the grid is one tap
    /// away. Regular width has room for the grid and shows only the grid.
    @AppStorage("channels.phoneMode") private var phoneMode = PhoneMode.onNow.rawValue

    private enum PhoneMode: String { case onNow, guide }
    private var windowMinutes: Double { hSize == .regular ? 180 : 120 }
    private var showsList: Bool { hSize != .regular && phoneMode == PhoneMode.onNow.rawValue }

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
                    if hSize != .regular {
                        Picker("View", selection: $phoneMode) {
                            Text("On Now").tag(PhoneMode.onNow.rawValue)
                            Text("Guide").tag(PhoneMode.guide.rawValue)
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                    if showsList {
                        OnNowList(channels: guide,
                                  onTune: tune(_:from:),
                                  onSchedule: { router.push(ChannelScheduleRoute(channelID: $0.id)) },
                                  onDelete: { deletingChannel = $0 })
                    } else {
                        EPGGuide(channels: guide,
                                 windowStart: windowStart ?? Date(),
                                 windowMinutes: windowMinutes,
                                 isLive: windowStart == nil,
                                 onShift: shift(by:),
                                 onJumpToNow: { windowStart = nil },
                                 onTune: tune(_:from:),
                                 onRail: { router.push(ChannelScheduleRoute(channelID: $0.id)) },
                                 onDelete: { deletingChannel = $0 })
                    }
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
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                // A toggle in a menu, in words: the icon-only toggle button
                // (v1.42.816) turned blue and said nothing of what it did
                // (a viewer, 2026-11-17: "TV enable or disable applies to what?").
                @Bindable var store = store
                Menu {
                    Button("Arrange Channels…", systemImage: "arrow.up.arrow.down") { showArrange = true }
                        .disabled(guide.isEmpty)
                    Toggle(isOn: $store.channelCommercialBreaks) {
                        Label("Commercial Breaks", systemImage: "tv")
                    }
                } label: {
                    Label("Channel Options", systemImage: "ellipsis.circle")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showCreate = true } label: {
                    Label("Create Channel", systemImage: "plus")
                }
            }
        }
        .task(id: store.dbVersion) { await load() }
        #if DEBUG
        // Harness door: AW_CHANNELS_MODE=guide|onNow opens that view, so the
        // device sweep can photograph both without a tap.
        .onAppear {
            if let m = ProcessInfo.processInfo.environment["AW_CHANNELS_MODE"],
               PhoneMode(rawValue: m) != nil { phoneMode = m }
        }
        #endif
        .alert("Delete \u{201C}\(deletingChannel?.title ?? "")\u{201D}?",
               isPresented: Binding(get: { deletingChannel != nil }, set: { if !$0 { deletingChannel = nil } }),
               presenting: deletingChannel) { ch in
            Button("Delete Channel", role: .destructive) { deleteUserChannel(ch) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("It is removed from your other devices too.")
        }
        .onChange(of: userChannels.count) { rebuild() }
        .onChange(of: arrangements.first?.modifiedAt) { rebuild() }
        .fullScreenCover(item: $playing) { box in
            if let cid = box.channelID, guide.contains(where: { $0.id == cid }) {
                SurfPlayer(channels: guide, channelID: cid, first: box,
                           weave: weaveCommercials(into:))
            } else if let player = PlayerView(lineup: box.items, startOffset: box.startOffset) {
                player.ignoresSafeArea()
            } else {
                CoverUnavailable(title: "Channel unavailable")
            }
        }
        .sheet(isPresented: $showCreate, onDismiss: rebuild) { CreateChannelSheet { made = $0 } }
        .sheet(isPresented: $showArrange) {
            ArrangeChannelsSheet(channels: guide, onDelete: deleteUserChannel(_:))
        }
    }

    /// Shift the visible window, clamped to the broadcast day (anchor → +20h),
    /// never earlier than the published schedule's first program.
    /// Landing within 5 minutes of NOW snaps back to live mode.
    private func shift(by minutes: Double) {
        let now = Date()
        let proposed = (windowStart ?? now).addingTimeInterval(minutes * 60)
        let floor = max(ChannelScheduler.dayAnchor(for: now),
                        ChannelSchedule.current?.firstStart ?? .distantPast)
        let ceiling = now.addingTimeInterval(20 * 3600)
        let clamped = min(max(proposed, floor), ceiling)
        windowStart = abs(clamped.timeIntervalSince(now)) < 300 ? nil : clamped
    }

    // MARK: schedule build (mirrors tvOS ChannelsView.rebuild)

    private func load() async {
        scheduleMissing = false
        scheduleMissing = await ChannelSchedule.load() == nil
        rebuild()
        #if DEBUG
        // Harness door: AW_TUNE_CHANNEL=<id> tunes that channel on launch.
        if let cid = ProcessInfo.processInfo.environment["AW_TUNE_CHANNEL"], playing == nil {
            // After the screen is up: a cover set during the first task is
            // dropped by the presentation machinery.
            try? await Task.sleep(for: .seconds(2))
            if let ch = guide.first(where: { $0.id == cid }),
               let slot = ch.slots.first(where: { $0.contains(Date()) })
                   ?? ch.slots.first(where: { $0.start > Date() }) {
                tune(ch, from: slot)
            }
        }
        #endif
    }

    /// A user channel, by its own id, with a tombstone so another device's
    /// copy does not bring it back (the schedule page's deleteChannel).
    private func deleteUserChannel(_ ch: GuideChannel) {
        guard ch.id.hasPrefix("user-") else { return }
        let gid = String(ch.id.dropFirst("user-".count))
        for uc in userChannels where uc.id == gid {
            ctx.delete(uc)
            SyncNudge.recordDeletion("ch:\(uc.id)", in: ctx)
        }
    }

    private func rebuild() {
        let now = Date()
        var out: [GuideChannel] = []
        var number = 2
        out += UserChannelLineup.guide(userChannels, store: store, playlists: playlists, now: now)
        number += out.count
        if let file = ChannelSchedule.current {
            out += ChannelSchedule.guide(file, store: store, firstNumber: number, now: now)
        }
        builtAt = now
        guide = GuideChannel.arranged(out, by: arrangements.first?.ids ?? [])
    }

    private func playable(_ items: [Catalog.Item]) -> [Catalog.Item] {
        items.filter { $0.videoURLParsed != nil }
    }

    // MARK: tune in

    private func tune(_ channel: GuideChannel, from slot: ScheduledProgram) {
        let programs = channel.slots.drop { $0.id != slot.id }.map(\.item)
        let now = Date()
        let offset = slot.contains(now) ? max(0, now.timeIntervalSince(slot.start)) : 0
        playing = ChannelLineup(items: weaveCommercials(into: Array(programs)), startOffset: offset,
                                channelID: channel.id)
    }

    /// #89: drop a vintage PD commercial between programs (gated by setting).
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
}

struct ChannelLineup: Identifiable {
    let id = UUID()
    let items: [Catalog.Item]
    var startOffset: TimeInterval = 0
    /// The guide channel this was tuned from — set when surfing is possible
    /// (iOS-DESIGN §2.5d).
    var channelID: String? = nil
}

// MARK: - On Now (iOS-DESIGN §2.5c): the phone's first view of Channels
//
// One row per channel, readable at any Dynamic Type size: the program airing
// now in full, how far in it is, when it ends, and what follows. The row tunes
// in; the calendar button opens the channel's day. A List reflows where a
// fixed-height grid row cannot, and it never cuts a five-minute cartoon down to
// a sliver of letters.

private struct OnNowList: View {
    /// The icon's square grows with Dynamic Type, or the symbol outgrows it.
    @ScaledMetric(relativeTo: .title3) private var iconSide: CGFloat = 44
    let channels: [GuideChannel]
    let onTune: (GuideChannel, ScheduledProgram) -> Void
    let onSchedule: (GuideChannel) -> Void
    let onDelete: (GuideChannel) -> Void

    var body: some View {
        // Redrawn every minute so progress and "ends" stay true while the
        // screen is open.
        TimelineView(.everyMinute) { context in
            List(channels) { ch in
                row(ch, now: context.date)
                    .swipeActions {
                        if ch.id.hasPrefix("user-") {
                            Button("Delete", systemImage: "trash", role: .destructive) { onDelete(ch) }
                        }
                    }
            }
            .listStyle(.plain)
        }
    }

    @ViewBuilder
    private func row(_ ch: GuideChannel, now: Date) -> some View {
        let current = ch.slots.first { $0.contains(now) }
        let next = ch.slots.first { $0.start >= (current?.end ?? now) }
        HStack(alignment: .top, spacing: 12) {
            Button {
                if let slot = current ?? next { onTune(ch, slot) } else if ch.id.hasPrefix("user-") { onDelete(ch) }
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: ch.icon)
                        .font(.title3)
                        .foregroundStyle(.white)
                        .frame(width: iconSide, height: iconSide)
                        .background(ch.accent.gradient, in: .rect(cornerRadius: 10))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ch.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        if let slot = current {
                            Text(slot.item.title)
                                .font(.headline)
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                            ProgressView(value: now.timeIntervalSince(slot.start),
                                         total: max(1, slot.end.timeIntervalSince(slot.start)))
                                .tint(ch.accent)
                            Text("Ends \(slot.end.formatted(date: .omitted, time: .shortened))")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        } else if let slot = next {
                            Text(slot.item.title)
                                .font(.headline)
                                .lineLimit(2)
                            Text("Starts \(slot.start.formatted(date: .omitted, time: .shortened))")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        if ch.slots.isEmpty {
                            Text("Nothing to play").font(.headline).foregroundStyle(.secondary)
                        }
                        if current != nil, let slot = next {
                            // A long title gives way; the time it starts is never cut (§2.5).
                            HStack(spacing: 0) {
                                Text("Next: \(slot.item.title)").lineLimit(1)
                                Text(" · \(slot.start.formatted(date: .omitted, time: .shortened))").fixedSize()
                            }
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(current.map { "\(ch.title), on now: \($0.item.title)" } ?? ch.title)
            .accessibilityHint(ch.slots.isEmpty ? "Asks to delete this channel" : "Tunes in")

            Button { onSchedule(ch) } label: {
                Image(systemName: "calendar")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("\(ch.title) schedule")
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Channel surfing in the player (iOS-DESIGN §2.5d)
//
// Owner, 2026-09-27: "allowing users to navigate easily around the channels."
// The phone guides people keep using let you change channel without leaving
// the picture (Pluto's 2026 redesign removed it and its rating fell from 3.15
// to 2.32). AVPlayerViewController takes no custom transport buttons on iOS, so
// a strip over the video — previous channel, the channel and what is on,
// next channel — shows on tune-in and with the player's own controls on a tap,
// then fades. Changing channel joins that channel's program where it is now.

private struct SurfPlayer: View {
    let channels: [GuideChannel]
    /// The channel on screen, by ID: the guide can rebuild while the player
    /// is up (a new catalog, a channel created or deleted), and a position in
    /// the old array then names a different channel in the new one.
    @State private var channelID: String
    @State private var lineup: ChannelLineup
    /// The episode and playlist players' clock: a tap that hides AVKit's
    /// controls hides the strip with them, instead of re-showing it.
    @State private var chrome = PlayerChromeTimer()
    /// What is on, opened from the capsule's middle; it closes with the chrome.
    @State private var showInfo = false
    @Environment(\.horizontalSizeClass) private var hSize
    let weave: ([Catalog.Item]) -> [Catalog.Item]

    init(channels: [GuideChannel], channelID: String, first: ChannelLineup,
         weave: @escaping ([Catalog.Item]) -> [Catalog.Item]) {
        self.channels = channels
        _channelID = State(initialValue: channelID)
        _lineup = State(initialValue: first)
        self.weave = weave
    }

    var body: some View {
        ZStack(alignment: .top) {
            if let player = PlayerView(lineup: lineup.items, startOffset: lineup.startOffset) {
                player.onTapVideo { chrome.toggle() }
                    .id(lineup.id)
                    .ignoresSafeArea()
            } else {
                CoverUnavailable(title: "Channel unavailable")
            }
            strip
                .opacity(chrome.visible ? 1 : 0)
                .allowsHitTesting(chrome.visible)
                .accessibilityHidden(!chrome.visible)
                .animation(.easeInOut(duration: 0.25), value: chrome.visible)
        }
        .onAppear { chrome.show() }
        .onChange(of: chrome.visible) { _, visible in if !visible { showInfo = false } }
        #if DEBUG
        // Harness door: AW_SURF=N changes channel N times, 6 s apart.
        .task {
            let n = Int(ProcessInfo.processInfo.environment["AW_SURF"] ?? "") ?? 0
            for _ in 0..<n {
                try? await Task.sleep(for: .seconds(6))
                surf(1)
            }
        }
        #endif
    }

    private var index: Int { channels.firstIndex { $0.id == channelID } ?? 0 }
    private var channel: GuideChannel { channels[index] }

    private var strip: some View {
        let now = Date()
        let onNow = channel.slots.first { $0.contains(now) }
        // Regular width (iOS-DESIGN §2.5d): a finger-sized capsule on a 13-inch
        // screen, where the phone's 44pt chevrons were the smallest thing on it.
        let wide = hSize == .regular
        let button: CGFloat = wide ? 60 : 44
        return HStack(spacing: wide ? 16 : 10) {
            Button { surf(-1) } label: {
                Image(systemName: "chevron.up").font(wide ? .title2.weight(.semibold) : .headline)
                    .frame(width: button, height: button)
            }
            .accessibilityLabel("Previous channel, \(channels[(index - 1 + channels.count) % channels.count].title)")
            // The middle opens what is on (a viewer, 2026-11-14: "a short info
            // description of what is currently playing"), held long enough to read.
            Button {
                showInfo.toggle()
                chrome.show(for: showInfo ? 15 : 4)
            } label: {
                VStack(spacing: 2) {
                    Text(channel.title).font(wide ? .headline : .subheadline.weight(.semibold))
                    if let onNow {
                        Text(onNow.item.title).font(wide ? .subheadline : .caption)
                            .foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(minWidth: wide ? 220 : 140)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(onNow?.item.displaySynopsis == nil)
            .accessibilityHint(onNow?.item.displaySynopsis == nil ? "" : "Shows what is on")
            .accessibilityIdentifier("surf.whatsOn")
            Button { surf(1) } label: {
                Image(systemName: "chevron.down").font(wide ? .title2.weight(.semibold) : .headline)
                    .frame(width: button, height: button)
            }
            .accessibilityLabel("Next channel, \(channels[(index + 1) % channels.count].title)")
        }
        .padding(.horizontal, 6)
        .foregroundStyle(.white)
        .background(.ultraThinMaterial, in: .capsule)
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) {
            // Beneath the capsule, without moving it.
            if showInfo, let item = onNow?.item, let text = item.displaySynopsis {
                info(item: item, text: text, wide: wide)
                    .offset(y: button + 12)
            }
        }
        .padding(.top, 64)
    }

    private func info(item: Catalog.Item, text: String, wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text).font(wide ? .body : .footnote).lineLimit(wide ? 6 : 5)
            if let source = item.synopsisProvenance {
                Text(source).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(width: wide ? 460 : 300, alignment: .leading)
        // An overlay is offered its parent's height (the capsule's): size to the text.
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(.white)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 16))
        .environment(\.colorScheme, .dark)
        .onTapGesture { showInfo = false; chrome.show() }
    }

    /// The shared rule (GuideChannel.surf).
    private func surf(_ step: Int) {
        guard let hop = GuideChannel.surf(channels, from: index, step: step) else { return }
        channelID = channels[hop.index].id
        lineup = ChannelLineup(items: weave(hop.programs), startOffset: hop.offset,
                               channelID: channels[hop.index].id)
        chrome.show()
    }
}

// MARK: - The touch EPG grid (proportional TV listing)
//
// tvOS's guide anatomy in the touch idiom: a pinned half-hour ruler
// (LazyVStack section header), a fixed channel rail on the left, and program
// blocks whose width is proportional to runtime on the shared window. Only the
// vertical axis scrolls; the WINDOW moves instead of a second scroll axis —
// chevrons or a horizontal swipe shift it ±90 min (clamped to the broadcast
// day), and "Now" snaps back to live with the red now-line.

private struct EPGGuide: View {
    let channels: [GuideChannel]
    let windowStart: Date
    let windowMinutes: Double
    let isLive: Bool
    let onShift: (Double) -> Void
    let onJumpToNow: () -> Void
    let onTune: (GuideChannel, ScheduledProgram) -> Void
    let onRail: (GuideChannel) -> Void
    let onDelete: (GuideChannel) -> Void

    private let railW: CGFloat = 76
    private let rowH: CGFloat = 64
    private var windowEnd: Date { windowStart.addingTimeInterval(windowMinutes * 60) }

    var body: some View {
        GeometryReader { geo in
            let timelineW = max(200, geo.size.width - railW - 16)
            let ppm = timelineW / windowMinutes
            VStack(spacing: 0) {
                controls
                ScrollView(.vertical) {
                    LazyVStack(spacing: 4, pinnedViews: [.sectionHeaders]) {
                        Section {
                            rows(ppm: ppm, timelineW: timelineW)
                        } header: {
                            ruler(timelineW: timelineW)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 24)
                }
            }
            // The touch substitute for a second scroll axis: a deliberate
            // horizontal swipe pages the window. High threshold + dominant-axis
            // check so vertical guide scrolling never triggers it.
            .gesture(
                DragGesture(minimumDistance: 40)
                    .onEnded { v in
                        guard abs(v.translation.width) > 70,
                              abs(v.translation.width) > abs(v.translation.height) * 1.5
                        else { return }
                        onShift(v.translation.width < 0 ? 90 : -90)
                    }
            )
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Button { onShift(-90) } label: {
                Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44).contentShape(.rect)
            }
            .accessibilityLabel("Earlier")
            Text(windowLabel)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .frame(maxWidth: .infinity)
            Button { onShift(90) } label: {
                Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44).contentShape(.rect)
            }
            .accessibilityLabel("Later")
            if !isLive {
                Button("Now") { onJumpToNow() }
                    .primaryButton()
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private var windowLabel: String {
        let f = Date.FormatStyle(date: .omitted, time: .shortened)
        return "\(windowStart.formatted(f)) – \(windowEnd.formatted(f))"
    }

    // The window's start (NOW when live), then the clock's own :00 and :30 at
    // their true positions; labels at start + 30 min read "12:31, 1:01…".
    private func ruler(timelineW: CGFloat) -> some View {
        let ppm = timelineW / CGFloat(windowMinutes)
        let cal = Calendar.current
        let toNext = Double(30 - cal.component(.minute, from: windowStart) % 30) * 60
            - Double(cal.component(.second, from: windowStart))
        // No mark in the last quarter hour: its label would run off the edge.
        let marks = stride(from: toNext, to: windowMinutes * 60 - 900, by: 1800)
            .map { windowStart.addingTimeInterval($0) }
        return ZStack(alignment: .topLeading) {
            tick(isLive ? "NOW" : windowStart.formatted(date: .omitted, time: .shortened),
                 strong: isLive)
                .offset(x: railW + 4)
            ForEach(marks, id: \.self) { t in
                let x = CGFloat(t.timeIntervalSince(windowStart) / 60) * ppm
                if x > 56 {   // one too close to the start would print over it
                    tick(t.formatted(date: .omitted, time: .shortened), strong: false)
                        .offset(x: railW + 4 + x)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 24, maxHeight: 24, alignment: .leading)
        .background(.background)   // pinned header must occlude rows beneath
    }

    private func tick(_ label: String, strong: Bool) -> some View {
        Text(label)
            .font(.caption2.weight(.bold))
            .foregroundStyle(strong ? Brand.primary : .secondary)
            .padding(.leading, 4)
            .overlay(alignment: .leading) {
                Rectangle().fill(.secondary.opacity(0.25)).frame(width: 1)
            }
    }

    @ViewBuilder
    private func rows(ppm: CGFloat, timelineW: CGFloat) -> some View {
        let now = Date()
        ForEach(channels) { ch in
            HStack(spacing: 4) {
                railCell(ch)
                    .contextMenu {
                        if ch.id.hasPrefix("user-") {
                            Button("Delete Channel", systemImage: "trash", role: .destructive) { onDelete(ch) }
                        }
                    }
                timeline(ch, ppm: ppm, timelineW: timelineW, now: now)
            }
            .frame(height: rowH)
        }
        // One red now-line across every row, only when NOW is in the window.
        .overlay(alignment: .topLeading) {
            if now >= windowStart && now < windowEnd {
                Rectangle()
                    .fill(Brand.primary.opacity(0.8))
                    .frame(width: 2)
                    .offset(x: railW + 4 + CGFloat(now.timeIntervalSince(windowStart) / 60) * ppm)
                    .allowsHitTesting(false)
            }
        }
    }

    private func railCell(_ ch: GuideChannel) -> some View {
        Button { onRail(ch) } label: {
            VStack(spacing: 3) {
                Image(systemName: ch.icon)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(ch.accent.gradient, in: .rect(cornerRadius: 7))
                Text(ch.title)
                    .font(.caption2.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(.secondary)
            }
            .frame(width: railW, height: rowH)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(ch.title) full schedule")
    }

    private func timeline(_ ch: GuideChannel, ppm: CGFloat, timelineW: CGFloat,
                          now: Date) -> some View {
        HStack(spacing: 2) {
            if ch.slots.isEmpty, ch.id.hasPrefix("user-") {
                Button { onDelete(ch) } label: {
                    Text("Nothing to play")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .frame(width: timelineW, height: rowH, alignment: .leading)
                        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
            ForEach(GuideChannel.blocks(ch.slots, from: windowStart, to: windowEnd,
                                        pointsPerMinute: ppm, spacing: 2, minWidth: 8)) { block in
                programBlock(block.slot, channel: ch, width: block.width, airing: block.slot.contains(now))
                    .padding(.leading, block.lead)
            }
            Spacer(minLength: 0)
        }
        .frame(width: timelineW, height: rowH, alignment: .leading)
        .clipped()
    }

    private func programBlock(_ slot: ScheduledProgram, channel: GuideChannel,
                              width: CGFloat, airing: Bool) -> some View {
        Button { onTune(channel, slot) } label: {
            // A block too narrow for words draws none: at 390pt a five-minute
            // cartoon is ~12pt wide, and its title broke into a column of
            // single letters. Its name is in the accessibility label and in
            // the channel's schedule.
            VStack(alignment: .leading, spacing: 2) {
                // Between 44 and 84pt a wrapped title broke mid-word ("Moo /
                // nbird"), so there it keeps to one line with an ellipsis.
                if width >= 44 {
                    Text(slot.item.title)
                        .font(.caption.weight(airing ? .bold : .semibold))
                        .lineLimit(width >= 84 ? 2 : 1)
                        .foregroundStyle(.primary)
                }
                Spacer(minLength: 0)
                if width >= 72 {
                    Text(slot.start, style: .time)
                        .font(.caption2.monospacedDigit())
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, airing ? 9 : 6)
            .padding(.trailing, 4)
            .padding(.vertical, 5)
            .frame(width: width, height: rowH, alignment: .topLeading)
            // Neutral; the channel's color is the bar (tvOS-DESIGN §9.1b).
            .background(Color(airing ? .systemGray4 : .secondarySystemBackground))
            .overlay(alignment: .leading) {
                if airing { Rectangle().fill(channel.accent).frame(width: 3) }
            }
            .clipShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)   // IPAD-DESIGN §11.1
        .help(slot.item.title)   // with a pointer, a block too narrow for words still names itself
        .filmContextMenu(slot.item.archiveID)   // the poster's menu (IPAD-DESIGN §11.2)
        .accessibilityLabel("\(slot.item.title), \(slot.start.formatted(date: .omitted, time: .shortened))")
    }
}

// MARK: - Full-day schedule for one channel

struct ChannelScheduleRoute: Hashable { let channelID: String }

/// A schedule's time column: as wide as the widest time in this locale at this
/// text size, on one line. A fixed 76pt broke "12:01 PM" in two on the iPad.
private struct ScheduleTime: View {
    let date: Date
    private static let widest: [String] = [0, 12].map { h in
        let d = Calendar.current.date(bySettingHour: h, minute: 58, second: 0, of: Date()) ?? Date()
        return d.formatted(date: .omitted, time: .shortened)
    }
    var body: some View {
        ZStack(alignment: .leading) {
            ForEach(Self.widest, id: \.self) { Text($0).hidden() }
            Text(date, style: .time)
        }
        .lineLimit(1)
        .font(.subheadline.monospacedDigit())
        .foregroundStyle(.secondary)
        .fixedSize()
    }
}

struct ChannelScheduleView: View {
    let channelID: String
    @Environment(AppStore.self) private var store
    @Environment(\.modelContext) private var ctx
    @State private var channel: GuideChannel?
    @State private var playing: ChannelLineup?
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    private var userChannelID: String? {
        channelID.hasPrefix("user-") ? String(channelID.dropFirst("user-".count)) : nil
    }

    var body: some View {
        ScrollViewReader { proxy in
        List {
            if let ch = channel {
                ForEach(runs(ch.slots), id: \.first!.id) { run in
                    if run.count >= 3 {
                        // Three or more shorts in a row fold into one line
                        // (iOS-DESIGN §2.5c): a cartoon channel is otherwise a
                        // wall of five-minute rows.
                        DisclosureGroup {
                            ForEach(run) { slot in slotRow(ch, slot) }
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                ScheduleTime(date: run.first!.start)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(run.count) short films")
                                        .font(.body)
                                    Text("Until \(run.last!.end.formatted(date: .omitted, time: .shortened))")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                    if run.contains(where: { $0.contains(Date()) }) {
                                        Text("On now").font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Brand.primary)
                                    }
                                }
                            }
                        }
                    } else {
                        ForEach(run) { slot in slotRow(ch, slot) }
                    }
                }
            }
        }
        .readableListWidth()
        // Opens on what is airing (§2.5c): the day starts at the broadcast
        // anchor, hours before now, and the viewer came for now.
        .onChange(of: channel?.id) {
            guard let ch = channel,
                  let run = runs(ch.slots).first(where: { r in r.contains { $0.contains(Date()) } })
            else { return }
            proxy.scrollTo(run.first!.id, anchor: .top)
        }
        }
        .navigationTitle(channel?.title ?? "Schedule")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if userChannelID != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(role: .destructive) { confirmDelete = true } label: {
                            Label("Delete Channel…", systemImage: "trash")
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                }
            }
        }
        .confirmationDialog("Delete “\(channel?.title ?? "this channel")”?",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Channel", role: .destructive) { deleteChannel() }
        } message: {
            Text("It is removed from your other devices too.")
        }
        .task(id: store.dbVersion) {
            if Channel.all.contains(where: { $0.id == channelID }) { _ = await ChannelSchedule.load() }
            build()
        }
        .fullScreenCover(item: $playing) { box in
            if let player = PlayerView(lineup: box.items, startOffset: box.startOffset) {
                player.ignoresSafeArea()
            } else {
                CoverUnavailable(title: "Channel unavailable")
            }
        }
    }

    /// Consecutive programs under fifteen minutes form one run; every other
    /// program is a run of one.
    private func runs(_ slots: [ScheduledProgram]) -> [[ScheduledProgram]] {
        var out: [[ScheduledProgram]] = []
        for slot in slots {
            let short = slot.end.timeIntervalSince(slot.start) < 15 * 60
            if short, let last = out.last?.last, last.end.timeIntervalSince(last.start) < 15 * 60 {
                out[out.count - 1].append(slot)
            } else {
                out.append([slot])
            }
        }
        return out
    }

    private func slotRow(_ ch: GuideChannel, _ slot: ScheduledProgram) -> some View {
        Button {
            let programs = ch.slots.drop { $0.id != slot.id }.map(\.item)
            let now = Date()
            let offset = slot.contains(now) ? max(0, now.timeIntervalSince(slot.start)) : 0
            playing = ChannelLineup(items: Array(programs), startOffset: offset)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                ScheduleTime(date: slot.start)
                VStack(alignment: .leading, spacing: 2) {
                    Text(slot.item.title).font(.body).foregroundStyle(.primary)
                    if slot.contains(Date()) {
                        Text("On now").font(.subheadline.weight(.semibold))
                            .foregroundStyle(Brand.primary)
                    }
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func build() {
        let now = Date()
        if Channel.all.contains(where: { $0.id == channelID }) {
            // The same published timeline as the guide, so the list and the
            // grid can never disagree about what is on.
            // Only this channel's programs are resolved, not the whole guide's.
            channel = ChannelSchedule.current.flatMap { file in
                let one = ChannelSchedule.Published(
                    gap: file.gap, programs: file.programs,
                    channels: file.channels.filter { $0.id == channelID })
                return ChannelSchedule.guide(one, store: store, firstNumber: 0, now: now).first
            }
        } else if channelID.hasPrefix("user-") {
            let gid = channelID.replacingOccurrences(of: "user-", with: "")
            let ucs = (try? ctx.fetch(FetchDescriptor<UserChannel>())) ?? []
            guard let uc = ucs.first(where: { $0.id == gid }) else { return }
            // The guide's own lineup, or the list and the grid name
            // different programs for the same hour.
            let lists = (try? ctx.fetch(FetchDescriptor<Playlist>())) ?? []
            let slots = UserChannelLineup.slots(uc, store: store, playlists: lists, now: now)
            channel = GuideChannel(id: channelID, number: 0, title: uc.name,
                                   accent: Color(hex: "#0047FF") ?? .blue,
                                   icon: "dot.radiowaves.left.and.right", slots: slots)
        }
    }

    /// Keyed by the channel's own id, with a tombstone so another device's
    /// copy does not bring it back.
    private func deleteChannel() {
        guard let gid = userChannelID else { return }
        let ucs = (try? ctx.fetch(FetchDescriptor<UserChannel>())) ?? []
        for uc in ucs where uc.id == gid {
            ctx.delete(uc)
            SyncNudge.recordDeletion("ch:\(uc.id)", in: ctx)
        }
        dismiss()
    }
}

// MARK: - Create channel (native Form)

private struct CreateChannelSheet: View {
    let onCreate: (String) -> Void
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @Environment(AppStore.self) private var store
    @State private var facets = CatalogFacets()
    @State private var options: [CatalogFacet: [FacetOption]] = [:]
    @State private var playlistID: String?
    @Query(sort: \Playlist.name) private var playlists: [Playlist]

    private var autoName: String {
        if let pid = playlistID, let list = playlists.first(where: { $0.id == pid }) { return list.name }
        return UserChannelLineup.autoName(facets)
    }
    private var canSave: Bool {
        playlistID != nil || !facets.isEmpty
    }

    var body: some View {
        NavigationStack {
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
                Section {
                    ForEach(UserChannelLineup.facets) { facet in
                        Picker(facet.label, selection: $facets[facet]) {
                            Text("Any").tag(String?.none)
                            ForEach(options[facet] ?? []) { o in
                                Text("\(facet.title(for: o.value)) (\(o.count.formatted()))").tag(String?.some(o.value))
                            }
                        }
                    }
                } header: {
                    Text("Filters")
                } footer: {
                    // A refusal, the only caption this form carries: Create
                    // is off until a filter is chosen (the Mac says the same).
                    if !canSave { Text("Choose at least one filter.") }
                }
                }
                Section("Name") {
                    TextField(autoName, text: $name)
                }
            }
            .navigationTitle("Create a Channel")
            .task(id: facets) { options = UserChannelLineup.options(facets, db: store.db) }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        let n = name.trimmingCharacters(in: .whitespaces)
                        let fromList = playlistID != nil
                        let channel = UserChannel(name: n.isEmpty ? autoName : n,
                                               genre: fromList ? nil : facets.genre,
                                               contentType: fromList ? nil : facets.contentType,
                                               decade: fromList ? nil : facets.decade,
                                               playlistID: playlistID)
                        ctx.insert(channel)
                        try? ctx.save()
                        onCreate("user-\(channel.id)")
                        SyncNudge.nudge(ctx)
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
                }
            }
        }
    }
}

// MARK: - Arrange channels (iOS-DESIGN 2.5d-a)

/// Every channel in the guide's order, always in edit mode: drag to move,
/// delete a channel of your own. The order is saved whole when the sheet
/// closes, so a channel that arrives later (a new preset) joins at the end.
private struct ArrangeChannelsSheet: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [GuideChannel]
    let onDelete: (GuideChannel) -> Void

    init(channels: [GuideChannel], onDelete: @escaping (GuideChannel) -> Void) {
        _rows = State(initialValue: channels)
        self.onDelete = onDelete
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(rows) { ch in
                    Label {
                        Text(ch.title)
                    } icon: {
                        Image(systemName: ch.icon)
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(ch.accent.gradient, in: .rect(cornerRadius: 7))
                    }
                    .deleteDisabled(!ch.id.hasPrefix("user-"))
                }
                .onMove { rows.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { offsets in
                    for i in offsets { onDelete(rows[i]) }
                    rows.remove(atOffsets: offsets)
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Arrange Channels")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        ChannelArrangement.save(rows.map(\.id), in: ctx)
                        dismiss()
                    }
                }
            }
        }
    }
}

#if DEBUG && SHOTS
// The screenshot copy's Gallery opens these; the views stay private to the app.
@MainActor func shotsSurfPlayer(_ channels: [GuideChannel], _ channelID: String, _ items: [Catalog.Item]) -> some View {
    SurfPlayer(channels: channels, channelID: channelID, first: ChannelLineup(items: items, startOffset: 0), weave: { $0 })
}
@MainActor func shotsCreateChannel() -> some View { CreateChannelSheet { _ in } }
@MainActor func shotsArrangeChannels(_ channels: [GuideChannel]) -> some View { ArrangeChannelsSheet(channels: channels, onDelete: { _ in }) }
#endif

#endif
