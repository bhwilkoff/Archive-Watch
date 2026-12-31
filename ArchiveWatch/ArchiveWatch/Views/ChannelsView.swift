#if os(tvOS)
import SwiftUI
import SwiftData

// #1 / Channels P2+P3: a real TV guide. Each preset channel plays the ONE UTC
// timeline the pipeline publishes (ChannelSchedule, tvOS-DESIGN §9.1); user
// channels keep the local ChannelScheduler. Rendered as an old-school EPG
// grid — channel rows × half-hour time columns, program titles filling the slots.
// Tuning in tunes the channel from whatever's airing now and plays straight
// through (the F4 ContinuousPlayback path), with vintage PD commercials between
// programs (#89). See docs/design/channels-tv-guide.md.
// Channel presets + GuideChannel moved to Models/Channels.swift (shared with iOS).

struct ChannelsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \UserChannel.createdAt, order: .reverse) private var userChannels: [UserChannel]
    @State private var playing: ChannelLineup?
    @State private var showCreate = false
    @State private var showCommercialOptions = false
    @State private var guide: [GuideChannel] = []
    @State private var builtAt = Date()
    /// The guide's NOW, advanced each minute so the now line and "on now"
    /// follow the clock while the page stays open.
    @State private var clock = Date()
    @State private var scheduleMissing = false
    /// The channel just made: the remote lands on it, wherever the arranged guide put it.
    @State private var made: String?
    @State private var deletingChannel: GuideChannel?
    @State private var showDeleteChannel = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if showCommercialOptions {
                CommercialBreakControl()
                    .padding(.horizontal, 80)
                    .padding(.bottom, 14)
                    .focusSection()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if scheduleMissing {
                ChannelGuideUnavailable { Task { await load() } }
                    .focusSection()
            } else if guide.isEmpty {
                Spacer()
                Text("Building the guide…")
                    .font(.title2).foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ChannelGuide(channels: guide, now: clock,
                             onTune: { ch, slot in tune(ch, from: slot) },
                             onDeleteChannel: { ch in deletingChannel = ch; showDeleteChannel = true },
                             onMove: move(_:by:),
                             landOn: made, onLanded: { made = nil })
            }
        }
        .background(Color.black.ignoresSafeArea())
        .task(id: store.visits) { await load() }
        .task {
            while !Task.isCancelled {
                let second = Calendar.current.component(.second, from: Date())
                try? await Task.sleep(for: .seconds(60 - second))
                guard !Task.isCancelled else { return }
                clock = Date()
                // The schedule was laid out for a window from `builtAt`; lay it
                // out again before the guide's window runs past it.
                if clock.timeIntervalSince(builtAt) > 3600, playing == nil { rebuild() }
            }
        }
        .confirmationDialog("Delete \u{201C}\(deletingChannel?.title ?? "")\u{201D}?",
                            isPresented: $showDeleteChannel,
                            titleVisibility: .visible) {
            Button("Delete Channel", role: .destructive) {
                if let ch = deletingChannel { deleteUserChannel(ch) }
                deletingChannel = nil
            }
            Button("Cancel", role: .cancel) { deletingChannel = nil }
        } message: {
            Text("It is removed from your other devices too.")
        }
        .fullScreenCover(item: $playing) { box in
            if let cid = box.channelID, let start = guide.firstIndex(where: { $0.id == cid }) {
                TVSurfPlayer(channels: guide, index: start, first: box,
                             weave: weaveCommercials(into:))
            } else if let screen = PlayerScreen(lineup: box.items, startOffset: box.startOffset,
                                                channelContext: true) {
                screen
            } else { ChannelUnavailable() }
        }
        #if DEBUG
        // Harness door: AW_TUNE_CHANNEL=N tunes the guide's Nth channel where
        // it is now (with AW_START_TAB=channels), so surfing can be measured
        // without walking the guide with the remote.
        .task(id: guide.count) {
            guard playing == nil, !guide.isEmpty,
                  let n = Int(ProcessInfo.processInfo.environment["AW_TUNE_CHANNEL"] ?? ""),
                  guide.indices.contains(n) else { return }
            let ch = guide[n], now = Date()
            if let slot = ch.slots.first(where: { $0.contains(now) }) { tune(ch, from: slot) }
        }
        #endif
        // fullScreenCover (not .sheet): a tvOS sheet leaves the TabView sidebar
        // visible at the edge, overlapping the modal's title (#4).
        .fullScreenCover(isPresented: $showCreate, onDismiss: rebuild) { CreateChannelSheet { made = $0 } }
    }

    private var header: some View {
        @Bindable var store = store
        return HStack(alignment: .center, spacing: 16) {
            Text("Channels")
                .font(.system(size: TVType.title, weight: .heavy, design: .serif))
                .foregroundStyle(.white)
            Spacer()
            // #3e: set commercial breaks (on/off + length) right from the guide,
            // without digging into Settings. Reveals the length pills below.
            // #8: white tint so the labels are legible on the dark header — the
            // default .bordered tint rendered as low-contrast blue text on black.
            Button { withAnimation(Motion.chrome) { showCommercialOptions.toggle() } } label: {
                Label("Commercials: \(commercialLabel)",
                      systemImage: store.channelCommercialBreaks ? "tv.fill" : "tv.slash")
            }
            .secondaryButton()
            // Analog VHS/CRT veneer over channel playback — the retro-TV companion
            // to commercial breaks. Toggled live; applied as an overlay in the player.
            Button { store.channelVHS.toggle() } label: {
                Label("VHS: \(store.channelVHS ? "On" : "Off")",
                      systemImage: store.channelVHS ? "tv.fill" : "tv.slash")
            }
            .secondaryButton()
            Button { showCreate = true } label: {
                Label("Create Channel", systemImage: "plus.circle.fill")
            }
            .secondaryButton()
        }
        .padding(.horizontal, 80)
        .padding(.top, 40)
        .padding(.bottom, 20)
        // #2: reach the header controls by pressing Up from any program in the
        // top channel row, not just the program beneath them (tvOS focus section).
        .focusSection()
    }

    private var commercialLabel: String {
        CommercialBreakControl.shortLabel(on: store.channelCommercialBreaks,
                                          seconds: store.commercialBreakMaxSeconds)
    }

    // MARK: - Schedule build

    private func load() async {
        scheduleMissing = false
        let file = await ChannelSchedule.load()
        scheduleMissing = file == nil
        rebuild()
    }

    private func rebuild() {
        let now = Date()
        var out: [GuideChannel] = []
        var number = 2
        // Fetched, not @Query'd: a second @Query here risks the macro's
        // cascade of resolution errors on tvOS (CLAUDE.md, commit e62601c).
        let playlists = (try? modelContext.fetch(FetchDescriptor<Playlist>())) ?? []
        out += UserChannelLineup.guide(userChannels, store: store, playlists: playlists, now: now)
        number += out.count
        if let file = ChannelSchedule.current {
            out += ChannelSchedule.guide(file, store: store, firstNumber: number, now: now)
        }
        builtAt = now
        clock = now
        guide = GuideChannel.arranged(out, by: ChannelArrangement.ids(in: modelContext))
    }

    /// Long-press → Move Up / Move Down / Move to Top: the remote has no drag.
    /// The whole order is saved, so every device lands on the same guide.
    private func move(_ channel: GuideChannel, by step: Int) {
        var ids = guide.map(\.id)
        guard let from = ids.firstIndex(of: channel.id) else { return }
        let to = step == Int.min ? 0 : min(max(from + step, 0), ids.count - 1)
        guard to != from else { return }
        ids.insert(ids.remove(at: from), at: to)
        ChannelArrangement.save(ids, in: modelContext)
        rebuild()
    }

    // The EPG shows program TITLES, not posters, so a channel needs PLAYABLE
    // items, not arty ones — requiring designed artwork needlessly emptied
    // channels (especially TV, whose art is sparse).
    private func playable(_ items: [Catalog.Item]) -> [Catalog.Item] {
        items.filter { $0.videoURLParsed != nil }
    }

    // MARK: - Tune in

    /// Delete a user-created channel — the affordance tvOS never had: channels
    /// could be CREATED here since the EPG shipped, but only iOS (swipe),
    /// Android (long-press) and web (rail tap) could remove one. Mirrors the
    /// iOS deletion exactly: SwiftData delete + the `ch:` tombstone so the
    /// removal propagates to every synced device instead of resurrecting.
    private func deleteUserChannel(_ channel: GuideChannel) {
        let gid = channel.id.replacingOccurrences(of: "user-", with: "")
        guard let uc = userChannels.first(where: { $0.id == gid }) else { return }
        modelContext.delete(uc)
        SyncNudge.recordDeletion("ch:\(uc.id)", in: modelContext)
        rebuild()
    }

    private func tune(_ channel: GuideChannel, from slot: ScheduledProgram) {
        let programs = channel.slots.drop { $0.id != slot.id }.map(\.item)
        // #92: if the tapped slot is the one airing NOW, join it in progress.
        let now = Date()
        let offset = slot.contains(now) ? max(0, now.timeIntervalSince(slot.start)) : 0
        playing = ChannelLineup(items: weaveCommercials(into: Array(programs)), startOffset: offset,
                                channelID: channel.id)
    }

    /// #89: drop a vintage PD commercial between programs (gated by setting).
    private func weaveCommercials(into programs: [Catalog.Item]) -> [Catalog.Item] {
        guard store.channelCommercialBreaks, programs.count > 1 else { return programs }
        let ads = store.dbRandomCommercials(limit: 60).filter { $0.videoURLParsed != nil }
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
    /// The guide channel this lineup came from; nil for lineups that are not
    /// a channel, which cannot be surfed.
    var channelID: String? = nil
}

// MARK: - Channel surfing (tvOS-DESIGN §9.1c)
//
// Owner, 2026-09-29: "Yes on up and down for Apple TV and Mac channels
// players." An up or down CLICK on the clickpad moves one channel and joins
// its program where it is now — the iPad's rule (iOS-DESIGN §2.5d) — and a
// banner names the channel and the program for four seconds. Swipes are
// untouched: a swipe down still opens the info panel.

private struct TVSurfPlayer: View {
    let channels: [GuideChannel]
    @State var index: Int
    @State var lineup: ChannelLineup
    @State private var bannerVisible = true
    @State private var hideTask: Task<Void, Never>?
    let weave: ([Catalog.Item]) -> [Catalog.Item]

    init(channels: [GuideChannel], index: Int, first: ChannelLineup,
         weave: @escaping ([Catalog.Item]) -> [Catalog.Item]) {
        self.channels = channels
        _index = State(initialValue: index)
        _lineup = State(initialValue: first)
        self.weave = weave
    }

    var body: some View {
        ZStack(alignment: .top) {
            if let screen = screen() {
                screen.id(lineup.id)
            } else {
                ChannelUnavailable()
            }
            if bannerVisible { banner.transition(.opacity) }
        }
        .onAppear { showBanner() }
        #if DEBUG
        // Harness door: AW_SURF=N changes channel N times, 8 s apart.
        .task {
            let n = Int(ProcessInfo.processInfo.environment["AW_SURF"] ?? "") ?? 0
            for _ in 0..<n {
                try? await Task.sleep(for: .seconds(8))
                surf(1)
            }
        }
        #endif
    }

    private func screen() -> PlayerScreen? {
        var s = PlayerScreen(lineup: lineup.items, startOffset: lineup.startOffset, channelContext: true)
        s?.onChannelStep = { surf($0) }
        return s
    }

    private var banner: some View {
        let channel = channels[index]
        let onNow = channel.slots.first { $0.contains(Date()) }
        return VStack(spacing: 4) {
            Text(channel.title).font(.headline)
            if let onNow {
                Text(onNow.item.title).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 36).padding(.vertical, 16)
        .background(.ultraThinMaterial, in: .capsule)
        .padding(.top, 60)   // inside the overscan-safe band
        .allowsHitTesting(false)
    }

    private func showBanner() {
        withAnimation(.easeInOut(duration: 0.2)) { bannerVisible = true }
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.3)) { bannerVisible = false }
        }
    }

    /// The shared rule (GuideChannel.surf).
    private func surf(_ step: Int) {
        guard let hop = GuideChannel.surf(channels, from: index, step: step) else { return }
        index = hop.index
        lineup = ChannelLineup(items: weave(hop.programs), startOffset: hop.offset,
                               channelID: channels[hop.index].id)
        showBanner()
    }
}

// MARK: - Commercial-break length control (Channels view + Settings)

/// User-selectable commercial-break behavior shown as a pill row: Off, or a max
/// length the player caps each ad at (0 = play in full). Drives
/// `AppStore.channelCommercialBreaks` + `commercialBreakMaxSeconds`. Reused by
/// the Channels header reveal and by Settings.
struct CommercialBreakControl: View {
    @Environment(AppStore.self) private var store

    private struct Opt: Identifiable { let id: Int; let label: String; let on: Bool; let secs: Int }
    private let opts: [Opt] = [
        .init(id: 0, label: "Off",         on: false, secs: 0),
        .init(id: 1, label: "30 sec",      on: true,  secs: 30),
        .init(id: 2, label: "1 min",       on: true,  secs: 60),
        .init(id: 3, label: "2 min",       on: true,  secs: 120),
        .init(id: 4, label: "3 min",       on: true,  secs: 180),
        .init(id: 5, label: "Full length", on: true,  secs: 0),
    ]

    private func isActive(_ o: Opt) -> Bool {
        o.on ? (store.channelCommercialBreaks && store.commercialBreakMaxSeconds == o.secs)
             : !store.channelCommercialBreaks
    }

    /// Short label for the toggle button ("Off" / "1 min" / "Full").
    static func shortLabel(on: Bool, seconds: Int) -> String {
        guard on else { return "Off" }
        if seconds == 0 { return "Full" }
        return seconds % 60 == 0 ? "\(seconds / 60) min" : "\(seconds) sec"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Commercial breaks between titles")
                .font(.system(size: TVType.meta, weight: .bold))
                .foregroundStyle(.white.opacity(0.85))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(opts) { o in
                        Chip(label: o.label, isOn: isActive(o)) {
                            store.channelCommercialBreaks = o.on
                            if o.on { store.commercialBreakMaxSeconds = o.secs }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}

// MARK: - The guide grid (proportional EPG)
//
// A real channel guide: a fixed time WINDOW (now → now + 3h) mapped across the
// width, with each program a block sized to its actual runtime (width ∝ minutes)
// on a shared time ruler — so programs start and end at their true times and
// stagger across channels instead of snapping to uniform columns.
//
// tvOS-native by construction: only the vertical axis scrolls (the reliable
// one), so the focus engine + automatic scroll-to-focus handle navigation —
// left/right walks a channel's programs, up/down lands on the temporally
// overlapping program in the adjacent channel (geometry-based focus). No fragile
// two-axis synchronized scrolling or offset-tracking required.

private struct ChannelGuide: View {
    let channels: [GuideChannel]
    let now: Date
    let onTune: (GuideChannel, ScheduledProgram) -> Void
    /// Non-nil for USER channels only: long-press any of the channel's program
    /// blocks → "Delete Channel". tvOS could CREATE channels but never delete
    /// them — the rail label isn't focusable, so the context menu rides the
    /// blocks, which are.
    var onDeleteChannel: ((GuideChannel) -> Void)? = nil
    var onMove: ((GuideChannel, Int) -> Void)? = nil
    var landOn: String? = nil
    var onLanded: () -> Void = {}

    private let railW: CGFloat = 250
    private let rowH: CGFloat = 92
    /// What the line above the grid names (tvOS-DESIGN §9.1b): the program
    /// focused last, so it holds while the header has focus.
    @State private var focusedSlot: (channel: GuideChannel, slot: ScheduledProgram?)?
    private let windowMinutes: Double = 180   // 3-hour glanceable window
    private var windowEnd: Date { now.addingTimeInterval(windowMinutes * 60) }

    var body: some View {
        GeometryReader { geo in
            let timelineW = max(600, geo.size.width - railW - 120)   // 60pt padding each side
            let ppm = timelineW / windowMinutes
            VStack(alignment: .leading, spacing: 10) {
            focusLine.padding(.horizontal, 80)
            ruler(timelineW: timelineW).padding(.horizontal, 60)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 8) {
                    ForEach(channels) { ch in
                        ChannelRow(channel: ch, now: now, windowEnd: windowEnd,
                                   railW: railW, rowH: rowH, ppm: ppm, timelineW: timelineW,
                                   onTune: onTune,
                                   onFocus: { slot in
                                       focusedSlot = (ch, slot)
                                       if ch.id == landOn { onLanded() }
                                   },
                                   onDeleteChannel: ch.id.hasPrefix("user-")
                                       ? onDeleteChannel.map { del in { del(ch) } }
                                       : nil,
                                   land: ch.id == landOn,
                                   isFirst: ch.id == channels.first?.id,
                                   isLast: ch.id == channels.last?.id,
                                   onMove: onMove.map { mv in { step in mv(ch, step) } })
                    }
                }
                .padding(.horizontal, 60)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            }
        }
        // A guide is a time axis: its blocks are sized by minutes and its rows
        // by the rail, so text cannot reflow into them. Held at the default
        // Text Size (tvOS-DESIGN §4.1a); focus names a program in full.
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    private var focusLine: some View {
        let first = channels.first.map { ch in
            (channel: ch, slot: ch.slots.first { $0.contains(now) })
        }
        let shown = focusedSlot ?? first
        return VStack(alignment: .leading, spacing: 2) {
            Text(shown.map { $0.slot?.item.title ?? $0.channel.title } ?? " ")
                .font(.system(size: TVType.heading, weight: .semibold))
                .foregroundStyle(.white)
            Text(verbatim: shown.map(facts) ?? " ")
                .font(.system(size: TVType.meta))
                .foregroundStyle(.white.opacity(0.7))
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true)   // each block's own label says the same
    }

    private func facts(_ f: (channel: GuideChannel, slot: ScheduledProgram?)) -> String {
        guard let slot = f.slot else { return "Nothing to play" }
        let time = Date.FormatStyle(date: .omitted, time: .shortened)
        return [f.channel.title,
                "\(slot.start.formatted(time)) – \(slot.end.formatted(time))",
                slot.item.year.map(String.init)].compactMap { $0 }.joined(separator: " · ")
    }

    // NOW at the left edge, then the clock's own :00 and :30 marks at their
    // true positions (labels at now+30 min read "10:29, 10:59…").
    private func ruler(timelineW: CGFloat) -> some View {
        let ppm = timelineW / windowMinutes
        let cal = Calendar.current
        let minute = cal.component(.minute, from: now)
        let toNext = Double(30 - minute % 30) * 60
            - Double(cal.component(.second, from: now))
        let firstMark = now.addingTimeInterval(toNext)
        let marks = stride(from: 0.0, to: windowMinutes * 60 - toNext - 900, by: 1800)   // none in the last quarter hour
            .map { firstMark.addingTimeInterval($0) }
        return ZStack(alignment: .topLeading) {
            tick("NOW", strong: true)
                .offset(x: railW)
            ForEach(marks, id: \.self) { t in
                let x = railW + CGFloat(t.timeIntervalSince(now) / 60) * ppm
                // A mark too close to NOW would print over it.
                if x - railW > 110 {
                    tick(t.formatted(date: .omitted, time: .shortened), strong: false)
                        .offset(x: x)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 30)
    }

    private func tick(_ label: String, strong: Bool) -> some View {
        Text(label)
            .font(.system(size: TVType.meta, weight: .bold))
            .foregroundStyle(strong ? Color(hex: "#FF5C35") ?? .orange : .white.opacity(0.6))
            .padding(.leading, 6)
            .overlay(alignment: .leading) {
                Rectangle().fill(.white.opacity(strong ? 0.35 : 0.12)).frame(width: strong ? 2 : 1)
            }
    }
}

private struct ChannelRow: View {
    let channel: GuideChannel
    let now: Date
    let windowEnd: Date
    let railW: CGFloat
    let rowH: CGFloat
    let ppm: CGFloat
    let timelineW: CGFloat
    let onTune: (GuideChannel, ScheduledProgram) -> Void
    let onFocus: (ScheduledProgram?) -> Void
    var onDeleteChannel: (() -> Void)? = nil
    var land = false
    var isFirst = false
    var isLast = false
    var onMove: ((Int) -> Void)? = nil

    private var blocks: [GuideBlock] {
        GuideChannel.blocks(channel.slots, from: now, to: windowEnd,
                            pointsPerMinute: ppm, spacing: 4, minWidth: 18)
    }

    var body: some View {
        HStack(spacing: 8) {
            rail
            HStack(spacing: 4) {
                if channel.slots.isEmpty, let onDeleteChannel {
                    // Select asks whether to delete it: there is nothing to play.
                    EmptyChannelBlock(width: timelineW, height: rowH, land: land,
                                      onFocus: { onFocus(nil) }, action: onDeleteChannel)
                }
                ForEach(blocks) { block in
                    let slot = block.slot
                    ProgramBlock(slot: slot,
                                 isNow: slot.start <= now && slot.end > now,
                                 accent: channel.accent, width: block.width, height: rowH,
                                 land: land && block.id == blocks.first?.id,
                                 onFocus: { onFocus(slot) }) {
                        onTune(channel, slot)
                    }
                    .accessibilityLabel("\(slot.item.title), \(slot.start.formatted(date: .omitted, time: .shortened)), \(channel.title)")
                    .padding(.leading, block.lead)
                    // User channels only: long-press → delete. The mirror of
                    // iOS's swipe-delete; same SwiftData delete + tombstone.
                    .contextMenu {
                        if let onMove {
                            if !isFirst {
                                Button { onMove(Int.min) } label: { Label("Move Channel to Top", systemImage: "arrow.up.to.line") }
                                Button { onMove(-1) } label: { Label("Move Channel Up", systemImage: "arrow.up") }
                            }
                            if !isLast {
                                Button { onMove(1) } label: { Label("Move Channel Down", systemImage: "arrow.down") }
                            }
                        }
                        if let onDeleteChannel {
                            Button(role: .destructive) {
                                onDeleteChannel()
                            } label: {
                                Label("Delete \u{201C}\(channel.title)\u{201D} Channel",
                                      systemImage: "trash")
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(width: timelineW, height: rowH, alignment: .leading)
        }
    }

    private var rail: some View {
        HStack(spacing: 12) {
            Image(systemName: channel.icon).font(.system(size: 26))
                .foregroundStyle(channel.accent)
                .frame(width: 36)
            Text(channel.title).font(.system(size: TVType.meta, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(width: railW, height: rowH, alignment: .leading)
    }
}

private struct ProgramBlock: View {
    let slot: ScheduledProgram
    let isNow: Bool
    let accent: Color
    let width: CGFloat
    let height: CGFloat
    var land = false
    let onFocus: () -> Void
    let action: () -> Void
    // The BUTTON's focus; @Environment(\.isFocused) read here stayed false.
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            // Narrower than this the block holds no word; the line above the
            // grid names it when focused (tvOS-DESIGN §9.1b).
            Text(width >= 96 ? slot.item.title : "")
                .font(.system(size: TVType.meta, weight: .semibold))
                .foregroundStyle(focused ? .black : .white.opacity(isNow ? 1 : 0.8))
                .lineLimit(width >= 190 ? 2 : 1)
                .truncationMode(.tail)
                .padding(.leading, isNow ? 18 : 12).padding(.trailing, 8).padding(.vertical, 10)
                .frame(width: width, height: height, alignment: .topLeading)
                .background(focused ? Color.white : Color(white: isNow ? 0.24 : 0.12))
                .overlay(alignment: .leading) {
                    if isNow { Rectangle().fill(accent).frame(width: 6) }
                }
                .clipShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(.card)
        .focused($focused)
        .onChange(of: focused) { _, on in if on { onFocus() } }
        .task(id: land) {
            // After the cover has given the focus back to the button that opened it.
            guard land, (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
            focused = true
        }
        .zIndex(focused ? 1 : 0)
    }
}

private struct EmptyChannelBlock: View {
    let width: CGFloat
    let height: CGFloat
    var land = false
    let onFocus: () -> Void
    let action: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            Text("Nothing to play")
                .font(.system(size: TVType.meta, weight: .semibold))
                .foregroundStyle(focused ? .black : .white.opacity(0.6))
                .padding(.horizontal, 18)
                .frame(width: width, height: height, alignment: .leading)
                .background(focused ? Color.white : Color(white: 0.12))
                .clipShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(.card)
        .focused($focused)
        .onChange(of: focused) { _, on in if on { onFocus() } }
        .task(id: land) {
            // After the cover has given the focus back to the button that opened it.
            guard land, (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
            focused = true
        }
    }
}

private struct ChannelUnavailable: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    var body: some View {
        VStack(spacing: 24) {
            Text("This channel has no playable titles yet.")
                .font(.system(size: TVType.body, weight: .semibold))
                .foregroundStyle(.white)
            Button("Back") { dismiss() }
                .primaryButton()
                .focused($focused)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .onAppear { focused = true }
    }
}

// MARK: - #1b user channels: create sheet

private struct CreateChannelSheet: View {
    let onCreate: (String) -> Void
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @Environment(AppStore.self) private var store
    @State private var facets = CatalogFacets()
    @State private var options: [CatalogFacet: [FacetOption]] = [:]
    @State private var playlistID: String?
    @State private var playlists: [Playlist] = []

    private func playlistName(_ id: String) -> String {
        playlists.first { $0.id == id }?.name ?? ""
    }

    /// Name the channel from its filters when the curator doesn't type one.
    private var autoName: String {
        if let playlistID { return playlistName(playlistID) }
        return UserChannelLineup.autoName(facets)
    }

    private var canSave: Bool {
        playlistID != nil || !facets.isEmpty
    }

    var body: some View {
        ScrollView {
            // Centered, fixed-width column so the modal reads as a native tvOS
            // form and never collides with the screen edges (#4).
            VStack(alignment: .leading, spacing: 40) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Create a Channel")
                        .font(.system(size: TVType.title, weight: .heavy, design: .serif))
                        .foregroundStyle(.white)
                }

                if !playlists.isEmpty {
                    PillSelectRow(title: "Playlist", options: playlists.map(\.id), label: playlistName,
                                  selection: $playlistID)
                }
                if playlistID == nil {
                    ForEach(UserChannelLineup.facets) { facet in
                        let list = options[facet] ?? []
                        PillSelectRow(title: facet.label, options: list.map(\.value),
                                      label: { v in
                                          let n = list.first { $0.value == v }?.count ?? 0
                                          return "\(facet.title(for: v))  \(n.formatted())"
                                      },
                                      selection: $facets[facet])
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Name").font(.system(size: TVType.meta, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                    TextField(autoName, text: $name)   // tvOS draws the field's own box
                }

                // Uniform full-width primary + secondary buttons (#4).
                VStack(spacing: 16) {
                    Button {
                        let n = name.trimmingCharacters(in: .whitespaces)
                        let fromList = playlistID != nil
                        let channel = UserChannel(name: n.isEmpty ? autoName : n,
                                               genre: fromList ? nil : facets.genre,
                                               contentType: fromList ? nil : facets.contentType,
                                               decade: fromList ? nil : facets.decade,
                                               playlistID: playlistID)
                        ctx.insert(channel)
                        try? ctx.save(); SyncNudge.nudge(ctx)
                        onCreate("user-\(channel.id)"); dismiss()
                    } label: {
                        Label("Create Channel", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .primaryButton().disabled(!canSave)
                    // The refusal, where Create is greyed out (the Mac's words).
                    if !canSave {
                        Text("Choose at least one filter.")
                            .font(.callout).foregroundStyle(.white.opacity(0.6))
                    }

                    Button { dismiss() } label: {
                        Text("Cancel")
                            .frame(maxWidth: .infinity)
                    }
                    .secondaryButton()
                }
                .padding(.top, 12)
            }
            .frame(maxWidth: 1080, alignment: .leading)
            .frame(maxWidth: .infinity)   // center the column
            .padding(.horizontal, 80)
            .padding(.vertical, 80)
        }
        .background(Color.black.ignoresSafeArea())
        .task(id: facets) { options = UserChannelLineup.options(facets, db: store.db) }
        .onAppear {
            playlists = ((try? ctx.fetch(FetchDescriptor<Playlist>())) ?? [])
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }
}

#if DEBUG && SHOTS
// The screenshot copy's Gallery opens these; the views stay private to the app.
@MainActor func shotsCreateChannelTV() -> some View { CreateChannelSheet { _ in } }
#endif

#endif
