#if os(tvOS)
import AppIntents
import SwiftUI

// Siri / Shortcuts entry points (Decision 015, M2).
//
// "Hey Siri, surprise me on Archive Watch" and friends. App Intents
// perform() runs in-process when openAppWhenRun is true, so it can't
// touch the SwiftUI @Environment Router/AppStore directly — it drops a
// request in this shared inbox, which RootView observes and acts on once
// the app is foreground. Pairs with the existing Surprise actions
// (Decision 014).

@MainActor
@Observable
final class IntentInbox {
    static let shared = IntentInbox()
    private init() {}

    enum Request: Equatable {
        case surprise              // jump to the Surprise tab
        case randomFilm            // play/open a random playable film
        case randomCategory        // open a random category's browse view
        case openItem(String)      // open a specific title by archiveID (deep link / Top Shelf)
        case playItem(String)      // open AND start playing (Top Shelf Play button, resume)
        case publicDomainDay       // the page (a reminder's tap, or the link)
        case openSharedList(PlaylistShare.Shared)   // a playlist someone sent as a link
    }

    /// Parse an `archivewatch://` deep link into a request. Returns nil for
    /// anything we don't recognise.
    ///
    /// `play` is what the Top Shelf's `playAction` emits (tvOS-DESIGN §15.5).
    /// It was missing here for the whole life of the Top Shelf feature, so every
    /// Press-Play on a Continue Watching tile launched the app and then did
    /// nothing — an unrouted deep link is a dead tile.
    static func request(for url: URL) -> Request? {
        // A SHARED PLAYLIST FIRST, and before the scheme guard on purpose: it
        // arrives as an ordinary https link (`/list/#<blob>`), because the
        // whole point is that it opens for somebody who has no app at all.
        // The playlist is INSIDE the url — there is nothing to look up, so
        // this resolves completely here.
        if let shared = PlaylistShare.shared(from: url) { return .openSharedList(shared) }
        guard url.scheme == "archivewatch" else { return nil }
        // `lastPathComponent` of a bare "archivewatch://item/" is "/", not "" —
        // so an id-less link used to parse as a request for the item named "/",
        // which resolves to nothing.
        func id(_ url: URL) -> String? {
            let c = url.lastPathComponent
            return (c.isEmpty || c == "/") ? nil : c
        }
        switch url.host {
        case "item":   return id(url).map { .openItem($0) }
        case "play":   return id(url).map { .playItem($0) }
        case "surprise":        return .surprise
        case "publicdomain":    return .publicDomainDay
        case "random":          return .randomFilm
        case "randomcategory":  return .randomCategory
        default:                return nil
        }
    }

    /// Set by an AppIntent; consumed (set back to nil) by RootView.
    var request: Request?
}

struct SurpriseMeIntent: AppIntent {
    static let title: LocalizedStringResource = "Surprise Me"
    static let description = IntentDescription("Open the Surprise screen to wander the archive.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentInbox.shared.request = .surprise
        return .result()
    }
}

struct RandomFilmIntent: AppIntent {
    static let title: LocalizedStringResource = "Random Film"
    static let description = IntentDescription("Open a random film from the archive.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentInbox.shared.request = .randomFilm
        return .result()
    }
}

struct RandomCategoryIntent: AppIntent {
    static let title: LocalizedStringResource = "Random Category"
    static let description = IntentDescription("Open a random category to browse.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentInbox.shared.request = .randomCategory
        return .result()
    }
}

struct ArchiveWatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenFilmIntent(),
            phrases: ["Open a film in \(.applicationName)", "Find a film in \(.applicationName)"],
            shortTitle: "Open Film", systemImageName: "film"
        )
        AppShortcut(
            intent: SurpriseMeIntent(),
            phrases: [
                "Surprise me on \(.applicationName)",
                "\(.applicationName) surprise me"
            ],
            shortTitle: "Surprise Me",
            systemImageName: "dice.fill"
        )
        AppShortcut(
            intent: RandomFilmIntent(),
            phrases: [
                "Play a random film on \(.applicationName)",
                "Random film on \(.applicationName)"
            ],
            shortTitle: "Random Film",
            systemImageName: "film.fill"
        )
        AppShortcut(
            intent: RandomCategoryIntent(),
            phrases: [
                "Open a random category on \(.applicationName)"
            ],
            shortTitle: "Random Category",
            systemImageName: "square.grid.2x2.fill"
        )
    }
}

#endif
