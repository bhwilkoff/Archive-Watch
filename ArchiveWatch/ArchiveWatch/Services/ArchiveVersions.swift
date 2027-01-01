import Foundation

// Every playable copy of a film that lives on its archive.org item, so the
// VIEWER can choose (owner, 2026-08-17: "providing the user with the ability
// to select themselves from the different video, audio, and captions
// available for each title").
//
// An archive.org item routinely holds several transfers of the same film — an
// uploader's original plus Archive-generated derivatives at lower bitrates —
// and the pipeline picks one. When that pick streams badly on a particular
// evening, or is simply a worse transfer, the app has been the only one with
// a say. This is the escape hatch, and it is also honest about what the
// Archive is: a place where the same film exists in several conditions.
//
// Fetched ON DEMAND when the viewer opens the picker, never at Detail load.
// The file list is exactly what /metadata returns, so it needs no catalog
// column (Decision 046's rule: detail-only data does not earn hot storage),
// costs nothing until asked for, and cannot go stale.
enum ArchiveVersions {

    struct Version: Identifiable, Hashable {
        let name: String            // the file name on the item
        let url: URL
        let sizeBytes: Int64
        let format: String          // archive.org's own label, e.g. "h.264"
        let heightPixels: Int?
        let isDerivative: Bool      // Archive-generated (h.264 by construction)
        /// The file's own name, shown ONLY when the facts above do not tell
        /// two copies apart. A multi-reel upload — Buster Keaton Rides Again
        /// is `reel1.mov` and `reel2.mov`, same size, same format, same
        /// height — otherwise renders as two identical rows, each of which is
        /// HALF THE FILM. A choice that plays the wrong half is worse than one
        /// that cannot play at all: it looks like it worked.
        var disambiguator: String?
        /// The archive.org item the file is on. A title's OWN item, or an
        /// upload the catalog merged into it (Decision 040) — owner,
        /// 2026-09-22, on Keaton's two Scarecrows: *"Why are there two
        /// versions of the same movie that aren't folded together as
        /// different versions that can be pulled in the versions picker?"*
        /// The merge folded the cards and left the sound copy unreachable.
        var sourceItemID: String = ""
        var isOtherUpload = false
        /// The uploader's file this one is, or was made from.
        var original: String = ""
        var seconds: Double?
        /// What a choice is remembered by: the bare file name for the title's
        /// own item (so every choice saved before this still reads), and
        /// `@item:name` for a merged upload's file.
        var choiceKey: String { isOtherUpload ? "@\(sourceItemID):\(name)" : name }

        var id: String { choiceKey }

        /// `480p · H.264 · 575 MB — Archive derivative`. Literal, not a
        /// judgement: "Best"/"Auto" labels hide what is actually being chosen,
        /// and the point of this screen is that the viewer can see it.
        var label: String {
            var parts: [String] = []
            if let h = heightPixels, h > 0 { parts.append("\(h)p") }
            let codec = format
                .replacingOccurrences(of: "h.264", with: "H.264", options: .caseInsensitive)
            if !codec.isEmpty { parts.append(codec) }
            parts.append(Self.sizeText(sizeBytes))
            if let d = disambiguator { parts.append(d) }
            if isOtherUpload { parts.append("another upload") }
            let origin = isDerivative ? "Archive derivative" : "uploader original"
            return parts.joined(separator: " · ") + " — " + origin
        }

        /// Same facts, no origin clause. The transport-bar menu is narrow and
        /// truncated the full label mid-phrase on the Apple TV — "H.264 -
        /// 563.2 MB — Archive" with the rest cut — which defeats a menu whose
        /// only job is to show what you are choosing. Where the copy CAME from
        /// matters when browsing on Detail; mid-film, resolution and size are
        /// what the viewer is deciding between.
        var compactLabel: String {
            var parts: [String] = []
            if let h = heightPixels, h > 0 { parts.append("\(h)p") }
            let codec = format
                .replacingOccurrences(of: "h.264", with: "H.264", options: .caseInsensitive)
            if !codec.isEmpty { parts.append(codec) }
            parts.append(Self.sizeText(sizeBytes))
            if let d = disambiguator { parts.append(d) }
            if isOtherUpload { parts.append("another upload") }
            return parts.joined(separator: " · ")
        }

        /// The transport bar cuts its menu titles at a fixed width, and the
        /// end of `compactLabel` (which file, which upload) is the only part
        /// that tells two copies apart. The title keeps that; the codec, the
        /// same on nearly every copy, moves to the subtitle.
        var menuTitle: String {
            var parts: [String] = []
            if let h = heightPixels, h > 0 { parts.append("\(h)p") }
            parts.append(Self.sizeText(sizeBytes))
            if let d = disambiguator { parts.append(d) }
            if isOtherUpload { parts.append("another upload") }
            return parts.joined(separator: " · ")
        }

        var menuSubtitle: String? {
            let codec = format
                .replacingOccurrences(of: "h.264", with: "H.264", options: .caseInsensitive)
            return codec.isEmpty ? nil : codec
        }

        private static func sizeText(_ bytes: Int64) -> String {
            let f = ByteCountFormatter()
            f.allowedUnits = [.useMB, .useGB]
            f.countStyle = .file
            return f.string(fromByteCount: bytes)
        }
    }

    /// Playable video copies on the item, best quality first.
    ///
    /// Containers Apple cannot open are filtered OUT rather than shown
    /// disabled — an option that cannot play is not a choice, it is a
    /// dead end with an explanation attached.
    ///
    /// But the test was `.mp4` ONLY, which is an EXTENSION test wearing a
    /// codec test's clothes. `.mov` and `.m4v` are the same QuickTime family
    /// AVFoundation is built on, and both were being hidden. A viewer on
    /// Reddit (2026-09-11) put it exactly right: "it doesn't give you the
    /// option to play the full quality original file unless it's h264 (or
    /// some other subset)" — and for the mov/m4v originals that was our
    /// filter, not Apple's limit.
    ///
    /// Measured over 80 random catalog items: of ~212 ORIGINAL uploads, 138
    /// are mp4, 6 mov and 2 m4v (now offered), against 46 avi, 12 mpeg and
    /// 7 mkv that AVFoundation genuinely will not open. Those stay out —
    /// answering them would mean bundling a third-party decoder, which this
    /// project does not do (CLAUDE.md: Apple frameworks only). Every item in
    /// the sample carried at least one mp4, so nobody is ever left without a
    /// playable copy by this rule.
    ///
    /// And a decoder would buy less than it sounds: sampled across 120 items,
    /// the .avi originals are 36 Cinepak to 6 DivX, and Cinepak is a 1992
    /// codec. The "full quality original" being withheld is, for most of
    /// these films, a file almost nothing plays.
    ///
    /// VERIFIED ON THE GLASS (Fireplace TV, Apple TV 4K 2nd gen, 2026-09-11):
    /// the Choose Version sheet for 1978_Astronaut-Candidates listed its
    /// QuickTime copies, and the two 119 MB derivatives that would otherwise
    /// have rendered identically read as
    /// "3_L001965_FR-B422_H264" and "2-of-3_L001965_FR-B422". Screenshot
    /// evidence, not the app's own report — the standing rule for tvOS.
    static let appleContainers = ["mp4", "mov", "m4v"]
    /// The ids of uploads merged into a title, set by the store that owns the
    /// catalog each time it opens one (`item_aliases`).
    @MainActor static var mergedIDs: ((String) -> [String])?

    /// `defaultURL` is the title's own file. For an episode held as one file
    /// of a whole-series item (Decision 166) it is REQUIRED: the item's other
    /// files are other episodes, so only that file and its derivatives are
    /// copies of this title, and without it there is nothing safe to offer.
    static func list(itemID: String, defaultURL: URL? = nil) async -> [Version] {
        if isBundleFile(itemID) {
            guard let path = StudioRoomCopy.path(from: defaultURL),
                  let slash = path.firstIndex(of: "/") else { return [] }
            return ordered(await files(on: String(path[..<slash]),
                                       sameOriginalAs: String(path[path.index(after: slash)...])))
        }
        let own = await files(on: itemID)
        let merged = await MainActor.run { mergedIDs?(itemID) ?? [] }
        var others: [Version] = []
        for other in merged where other != itemID {
            for var v in await files(on: other) {
                v.isOtherUpload = true
                others.append(v)
            }
        }
        return ordered(own + others)
    }

    private static func files(on itemID: String, sameOriginalAs file: String? = nil) async -> [Version] {
        guard let metaURL = URL(string: "https://archive.org/metadata/\(itemID)") else { return [] }
        var req = URLRequest(url: metaURL)
        req.timeoutInterval = 15
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let files = obj["files"] as? [[String: Any]] else { return [] }

        let root = file.map { file in
            files.first { ($0["name"] as? String) == file }
                .flatMap { $0["original"] as? String } ?? file
        }
        var out: [Version] = []
        for f in files {
            if let root, (f["name"] as? String) != root, (f["original"] as? String) != root { continue }
            guard let name = f["name"] as? String,
                  appleContainers.contains(where: { name.lowercased().hasSuffix(".\($0)") }),
                  let sizeStr = f["size"] as? String, let size = Int64(sizeStr),
                  size > 5_000_000,                  // a stub, a sample, or a thumbnail
                  let encoded = name.addingPercentEncoding(
                    withAllowedCharacters: .urlPathAllowed),
                  let url = URL(string: "https://archive.org/download/\(itemID)/\(encoded)")
            else { continue }
            let format = (f["format"] as? String) ?? ""
            var v = Version(
                name: name,
                url: url,
                sizeBytes: size,
                format: format,
                heightPixels: (f["height"] as? String).flatMap { Int($0) },
                isDerivative: (f["source"] as? String) == "derivative")
            v.sourceItemID = itemID
            v.original = v.isDerivative ? (f["original"] as? String ?? name) : name
            v.seconds = duration(f["length"] as? String)
            out.append(v)
        }
        return out
    }

    /// archive.org writes a length as seconds ("5534.12") or as a clock ("1:32:14").
    static func duration(_ raw: String?) -> Double? {
        guard let parts = raw?.split(separator: ":").map({ Double($0) }), !parts.isEmpty,
              !parts.contains(where: { $0 == nil }) else { return nil }
        let t = parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
        return t > 0 ? t : nil
    }

    private static func ordered(_ out: [Version]) -> [Version] {
        // RESOLUTION first, size only to break ties. Sorting by size alone
        // was wrong and the device showed it: Utopia's 240p MPEG-4 copy is
        // 591 MB against 563 MB for its 480p H.264, because MPEG-4 Part 2 is
        // far less efficient — so the worse picture sorted above the better
        // one. Bytes measure the encoder, not the transfer.
        var sorted = out.sorted {
            let (a, b) = ($0.heightPixels ?? 0, $1.heightPixels ?? 0)
            return a == b ? $0.sizeBytes > $1.sizeBytes : a > b
        }
        // Two copies that render the same label are not a choice. Name them.
        let counts = Dictionary(grouping: sorted, by: { $0.compactLabel })
            .mapValues(\.count)
        for i in sorted.indices where (counts[sorted[i].compactLabel] ?? 0) > 1 {
            sorted[i].disambiguator = Self.stem(sorted[i].name)
        }
        return sorted
    }

    /// The file's base name, without directory or extension — `reel1` from
    /// `busterkeatonridesagain/busterkeatonridesagainreel1.mov`. Long archive
    /// names repeat the item id, which tells the viewer nothing, so the tail
    /// is what is kept.
    static func stem(_ name: String) -> String {
        let base = (name as NSString).lastPathComponent
        let noExt = (base as NSString).deletingPathExtension.trimmingCharacters(in: .whitespaces)
        guard noExt.count > 24 else { return noExt }
        // Cut at a separator, not mid-token: a bare suffix produced
        // "-38_L001973_FR-B463_H264", which starts inside a word and reads
        // like damage rather than a name.
        let tail = String(noExt.suffix(24))
        if let i = tail.firstIndex(where: { $0 == "_" || $0 == "-" }) {
            let trimmed = tail[tail.index(after: i)...].trimmingCharacters(in: .whitespaces)
            if trimmed.count >= 8 { return trimmed }
        }
        return tail
    }

    // MARK: - Per-title choice

    /// The viewer's chosen file for a title, if they have made one.
    ///
    /// Device-local on purpose, and NOT synced with favorites and progress:
    /// the right copy depends on this screen and this network, so an Apple TV
    /// on wired gigabit and a phone on cellular should not have to agree.
    /// Stored by file NAME rather than URL so it survives archive.org moving
    /// its storage nodes around (Decisions 031/034).
    /// Is `v` the copy that plays? The viewer's choice when there is one;
    /// otherwise the catalog's own file (never a copy from another upload).
    /// One rule for every Apple platform's version menu (tvOS v1.42.854): a
    /// menu that checked only an explicit choice showed every circle empty.
    static func isPlaying(_ v: Version, chosen: String?, defaultURL: URL?) -> Bool {
        if let chosen { return chosen == v.choiceKey }
        return !v.isOtherUpload && (defaultURL?.lastPathComponent.removingPercentEncoding == v.name
            || StudioRoomCopy.path(from: defaultURL) == "\(v.sourceItemID)/\(v.name)")
    }

    static func chosenName(for archiveID: String) -> String? {
        defaults.dictionary(forKey: key)?[archiveID] as? String
    }

    static func choose(_ version: Version?, for archiveID: String) {
        remember(works: nil, insteadOf: "", for: archiveID)     // a person's choice starts over
        var map = defaults.dictionary(forKey: key) ?? [:]
        if let version { map[archiveID] = version.choiceKey } else { map.removeValue(forKey: archiveID) }
        defaults.set(map, forKey: key)
    }

    /// §D41 — a saved setup's copy, `<item>/<file>`, made the choice, so
    /// `preferredURL` returns exactly that file (a merged upload's included).
    /// The title's own default file clears the choice rather than pinning it.
    static func chooseCopy(_ path: String, for archiveID: String, defaultURL: URL?) {
        if let d = defaultURL, StudioRoomCopy.path(from: d) == path {
            setChoiceKey(nil, for: archiveID)
        } else if let key = StudioSetup.choiceKey(forCopy: path, archiveID: archiveID) {
            setChoiceKey(key, for: archiveID)
        }
    }

    /// The copy that plays, as `<item>/<file>`.
    static func copyPath(for archiveID: String, default fallback: URL?) -> String? {
        if let key = chosenName(for: archiveID) {
            return StudioSetup.copyPath(choiceKey: key, archiveID: archiveID)
        }
        return StudioRoomCopy.path(from: fallback)
    }

    /// The raw stored choice — for a caller that must put back exactly what
    /// was there (the §D41 self-test restores the owner's choice).
    static func setChoiceKey(_ key: String?, for archiveID: String) {
        var map = defaults.dictionary(forKey: self.key) ?? [:]
        if let key { map[archiveID] = key } else { map.removeValue(forKey: archiveID) }
        defaults.set(map, forKey: self.key)
    }

    /// The URL to actually play: the viewer's choice when they made one,
    /// otherwise the pipeline's pick unchanged.
    ///
    /// Rebuilt from the stored file NAME rather than looked up in a list, so
    /// the player never has to fetch /metadata to honour a choice — the
    /// download URL for a file on an item is deterministic. That also keeps
    /// the choice working when the Archive is slow to answer, which is
    /// precisely the evening someone reaches for a lighter copy.
    /// Scenes (iOS-DESIGN §5.2c, WEB-DESIGN §4.4e): up to 12 of archive.org's
    /// own per-minute frames (`<file>.thumbs/<name>_SSSSSS.jpg`, the suffix is
    /// the second) of the copy that will PLAY — uploads of one film differ in
    /// length, so another copy's frame would start at the wrong moment.
    struct Scene: Hashable, Sendable { let seconds: Int; let image: URL }

    @MainActor
    static func scenes(for archiveID: String, default fallback: URL) async -> [Scene] {
        let url = preferredURL(for: archiveID, default: fallback)
        let parts = url.path.split(separator: "/", maxSplits: 2).map(String.init)
        guard url.host == "archive.org", parts.count == 3, parts[0] == "download",
              let metaURL = URL(string: "https://archive.org/metadata/\(parts[1])") else { return [] }
        let item = parts[1], file = parts[2]
        var req = URLRequest(url: metaURL)
        req.timeoutInterval = 12
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let files = obj["files"] as? [[String: Any]] else { return [] }
        let frames: [Scene] = files.compactMap { f in
            guard f["format"] as? String == "Thumbnail", f["original"] as? String == file,
                  let name = f["name"] as? String,
                  let m = name.range(of: #"_(\d{6})\.jpg$"#, options: .regularExpression),
                  let t = Int(name[m].dropFirst().prefix(6)), t >= 30,
                  let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                  let image = URL(string: "https://archive.org/download/\(item)/\(encoded)")
            else { return nil }
            return Scene(seconds: t, image: image)
        }.sorted { $0.seconds < $1.seconds }
        guard frames.count >= 4 else { return [] }
        let want = min(12, frames.count)
        return (0..<want).map { frames[$0 * frames.count / want] }
    }

    static func preferredURL(for archiveID: String, default fallback: URL) -> URL {
        // IN A WATCH TOGETHER ROOM THE HOST CHOOSES: the room's copy, or the
        // title's default, never this viewer's own choice (StudioRoomCopy).
        if let room = StudioRoomCopy.url(for: archiveID, default: fallback) {
            awdiag("AWROOMCOPY %@ plays the room's copy %@", archiveID, room.absoluteString)
            return room
        }
        let wanted = chosenName(for: archiveID)
        guard let key = workingKey(for: archiveID, insteadOf: wanted ?? choiceKey(of: fallback, title: archiveID))
                ?? wanted else { return fallback }
        let (item, name) = location(of: key, title: archiveID)
        guard let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://archive.org/download/\(item)/\(encoded)")
        else { return fallback }
        return url
    }

    // MARK: - The copy that worked

    /// What a play URL is remembered by (see `Version.choiceKey`).
    static func choiceKey(of url: URL, title archiveID: String) -> String? {
        guard let path = StudioRoomCopy.path(from: url), let slash = path.firstIndex(of: "/") else { return nil }
        let item = String(path[..<slash]), name = String(path[path.index(after: slash)...])
        return item == archiveItem(archiveID) ? name : "@\(item):\(name)"
    }

    private static let rememberFor: TimeInterval = 14 * 86_400
    private static let workingStore = "aw.workingCopy.byArchiveID"

    /// `works` played where `failed` would not. Kept two weeks, on this device: a
    /// slow server recovers, and the better copy deserves another chance.
    static func remember(works: String?, insteadOf failed: String, for archiveID: String) {
        var map = defaults.dictionary(forKey: workingStore) ?? [:]
        map[archiveID] = works.map { ["works": $0, "failed": failed, "at": Date().timeIntervalSince1970] as [String: Any] }
        defaults.set(map, forKey: workingStore)
    }

    /// The copy that plays when it is not the title's own: remembered, else chosen.
    static func playingKey(for archiveID: String, default own: URL?) -> String? {
        let chosen = chosenName(for: archiveID)
        return workingKey(for: archiveID, insteadOf: chosen ?? own.flatMap { choiceKey(of: $0, title: archiveID) })
            ?? chosen
    }

    static func workingKey(for archiveID: String, insteadOf wanted: String?) -> String? {
        guard let m = defaults.dictionary(forKey: workingStore)?[archiveID] as? [String: Any],
              let works = m["works"] as? String, m["failed"] as? String == wanted,
              let at = m["at"] as? Double, Date().timeIntervalSince1970 - at < rememberFor else { return nil }
        return works
    }

    /// `@item:name` is a merged upload's file; anything else is a file on the
    /// title's own item.
    static func location(of key: String, title archiveID: String) -> (item: String, name: String) {
        let own = archiveItem(archiveID)
        guard key.hasPrefix("@"), let colon = key.firstIndex(of: ":") else { return (own, key) }
        let item = String(key[key.index(after: key.startIndex)..<colon])
        let name = String(key[key.index(after: colon)...])
        return item.isEmpty || name.isEmpty ? (own, key) : (item, name)
    }

    // Not `Catalog.archiveItemID`: tools/test_studio_all.sh compiles this file without Catalog.swift.
    static func archiveItem(_ archiveID: String) -> String { StudioSetup.archiveItem(archiveID) }
    static func isBundleFile(_ archiveID: String) -> Bool { archiveID.contains("@") }

    private static var defaults: UserDefaults { .standard }
    private static let key = "aw.versionChoice.byArchiveID"
}
