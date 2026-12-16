import Foundation

// WHEN A COPY WILL NOT PLAY (tvOS-DESIGN §8.0; Android's CopyPlan.kt is this rule
// in Kotlin, held by the same cases).
//
// Owner, 2026-12-16: *"the resiliency of the player ... choosing a working version
// of a title if the default version fails to play."* One other copy was tried, none
// for a picture the box cannot decode, never another upload of the film, and what
// worked was forgotten.

enum CopyPlan {
    /// Copies of one title tried before the viewer is told.
    static let most = 4

    /// The untried copies that are THIS film, best bet first: a lighter copy of the
    /// same file (the usual trouble is a slow server), then another upload (another
    /// server), then the rest.
    ///
    /// A reel, a part or another episode is never offered: it would look as if it
    /// had worked. On the title's own item only the same original's files qualify;
    /// another upload must run as long as the copy that failed.
    static func order(_ all: [ArchiveVersions.Version], failed: String, runtime: Double?,
                      tried: Set<String>) -> [ArchiveVersions.Version] {
        let bad = all.first { $0.choiceKey == failed }
        let length = bad?.seconds ?? runtime
        let ours = all.filter { v in
            guard !tried.contains(v.choiceKey) else { return false }
            if let bad, v.sourceItemID == bad.sourceItemID { return v.original == bad.original }
            guard v.isOtherUpload || bad?.isOtherUpload == true,
                  let s = v.seconds, let length, length > 0 else { return false }
            return abs(s - length) <= max(20, length * 0.03)
        }
        func same(_ v: ArchiveVersions.Version) -> Bool { v.sourceItemID == bad?.sourceItemID }
        let size = bad?.sizeBytes ?? .max
        let lighter = ours.filter { same($0) && $0.sizeBytes < size / 2 }.sorted { $0.sizeBytes > $1.sizeBytes }
        // About the size of the copy that failed, or lighter, before anything heavier:
        // a 3.6 GB upload is a poor answer to a film that would not start. Then
        // archive.org's own H.264, which every device plays.
        let roomy = bad.map { $0.sizeBytes / 4 * 5 } ?? 1_500_000_000
        func better(_ a: ArchiveVersions.Version, _ b: ArchiveVersions.Version) -> Bool {
            let (fa, fb) = (a.sizeBytes <= roomy, b.sizeBytes <= roomy)
            if fa != fb { return fa }
            if a.isDerivative != b.isDerivative { return a.isDerivative }
            return fa ? a.sizeBytes > b.sizeBytes : a.sizeBytes < b.sizeBytes
        }
        let first = [lighter.first, ours.filter { !same($0) }.sorted(by: better).first].compactMap { $0 }
        return first + ours.filter { v in !first.contains { $0.choiceKey == v.choiceKey } }.sorted(by: better)
    }
}

/// One title's search for a copy that plays. Every Apple player holds one.
@MainActor
final class CopyRescue {
    private var title = ""
    private var wanted = ""                 // the copy that should have played
    private var playing = ""
    private var baked: URL?
    private var runtime: Double?
    private var copies: [ArchiveVersions.Version]?
    private var search: Task<Void, Never>?
    private(set) var tried: Set<String> = []

    /// `url` is about to play. The list is fetched now, so a failure can switch at once.
    func begin(title: String, playing url: URL, own: URL?, baked: URL?, runtime: Double?) {
        guard let key = ArchiveVersions.choiceKey(of: url, title: title) else { return }
        playing = key
        guard title != self.title else { return }
        self.title = title; self.baked = baked; self.runtime = runtime
        wanted = key
        tried = []; copies = nil
        search?.cancel()
        search = Task { [weak self] in
            let found = await ArchiveVersions.list(itemID: title, defaultURL: own)
            guard !Task.isCancelled, let self else { return }
            self.copies = found
        }
    }

    private func pick(limit: Int) -> URL? {
        guard !title.isEmpty, !StudioRoomCopy.isActive(for: title), tried.count < limit else { return nil }
        let used = tried.union([playing])
        if let copies, !copies.isEmpty {
            return CopyPlan.order(copies, failed: wanted, runtime: runtime, tried: used).first?.url
        }
        // Only when the list could not be had: the list is checked for length here,
        // and the catalog's own pick was once another film (2026-12-16).
        guard let baked, let k = ArchiveVersions.choiceKey(of: baked, title: title), !used.contains(k) else { return nil }
        return baked
    }

    /// Something to switch to, without waiting for anything.
    var hasNext: Bool { pick(limit: CopyPlan.most) != nil }

    /// The copy playing now has failed: the one to play instead, or nil.
    func next(limit: Int = CopyPlan.most) async -> URL? {
        guard !title.isEmpty else { return nil }
        let id = title
        tried.insert(playing)
        await search?.value
        guard id == title else { return nil }
        return pick(limit: limit)
    }

    /// The picture has held. A copy found by failing is played first next time.
    func held() {
        guard !title.isEmpty, playing != wanted, tried.contains(wanted) else { return }
        ArchiveVersions.remember(works: playing, insteadOf: wanted, for: title)
    }
}
