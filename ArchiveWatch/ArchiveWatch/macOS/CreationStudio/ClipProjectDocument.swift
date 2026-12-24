#if os(macOS)
import SwiftUI
import Combine
import UniformTypeIdentifiers

// The `.archiveproj` document (docs/macOS-DESIGN.md §2; de-risk spike #1 — "the weakest
// seam"). Rule 2b: a reference PACKAGE (a directory bundle), NOT archive.org bytes —
// it holds the timeline JSON + (later) project-local imports + a caches/ subfolder.
//
// Phase-1 spike note: we prototype on ReferenceFileDocument (a reference type fits an
// incrementally-mutated object graph + gives autosave/Versions/undo for free). The
// documented limitation — ReferenceFileDocument exposes NO document file URL and saves on
// the main thread — is fine for the timeline JSON but NOT for resolving relative cache
// paths or holding security-scoped bookmarks to the archive cache. When Unit 2's engine
// needs the document's URL + bookmarks, migrate the backbone to NSDocument +
// NSHostingController (the macos-native-app-shell skill's budgeted step). Until then this
// proves the package read/write round-trip.
//
// Durable media: project-local media (imported music + recorded voiceover) is EMBEDDED into
// a `media/` subdirectory of the package on save and extracted back to the working cache on
// open — so the edit travels to another Mac and survives a Caches purge, WITHOUT needing the
// document URL or security-scoped bookmarks (the bytes live inside the package). The engine
// keeps resolving media by filename from ProjectMediaCache (the disposable working copy);
// the package is the durable source of truth. archive.org video stays a remote reference.

extension UTType {
    /// Exported package type for Archive Watch projects. Must match the
    /// UTExportedTypeDeclarations entry in Info-macOS.plist exactly.
    static let archiveProject = UTType(exportedAs: "org.archivewatch.project")
}

// NOT @MainActor — this is the fix for "saving crashes the app" (EXC_BREAKPOINT on a
// background queue). On macOS 26 / Swift 6, SwiftUI's `@preconcurrency ReferenceFileDocument`
// save machinery calls `snapshot(contentType:)` OFF the main thread; if that method is
// main-actor-isolated (which it is when the class is `@MainActor`), the Swift-6 runtime's
// actor-executor assertion TRAPS when it's invoked off-main. So the document stays
// non-isolated: `snapshot()`/`fileWrapper()` run on whatever queue SwiftUI uses, touching only
// the value-type `project` (a `ClipProject`, fully `Sendable`) + nonisolated statics. The
// `@Published var project` is mutated by the @MainActor editor on the main thread and read by
// the save off-main; `ClipProject` is a value type (copy-on-read), so `@unchecked Sendable`
// over it is safe in practice — and infinitely safer than a guaranteed crash on every save.
final class ClipProjectDocument: ReferenceFileDocument, @unchecked Sendable {
    typealias Snapshot = ClipProject

    static var readableContentTypes: [UTType] { [.archiveProject] }
    static var writableContentTypes: [UTType] { [.archiveProject] }

    /// The live, observable project. Editor views mutate this; SwiftUI autosaves.
    @Published var project: ClipProject

    nonisolated private static let timelineFileName = "timeline.json"
    nonisolated private static let mediaDirName = "media"

    init() { project = .empty }

    init(configuration: ReadConfiguration) throws {
        // The document is a directory wrapper (package); read timeline.json from it.
        // Tolerate a flat-file fallback so a future format change can't orphan old files.
        let root = configuration.file
        let data: Data
        if root.isDirectory, let child = root.fileWrappers?[Self.timelineFileName],
           let d = child.regularFileContents {
            data = d
        } else if let d = root.regularFileContents {
            data = d
        } else {
            throw CocoaError(.fileReadCorruptFile)
        }
        project = try Self.decoder.decode(ClipProject.self, from: data)
        // Extract embedded media (music / voiceover) back to the working cache, so the engine
        // finds them by filename even on a different Mac / after the cache was purged. The package
        // is the durable, portable store; ProjectMediaCache is the disposable working copy.
        if root.isDirectory, let media = root.fileWrappers?[Self.mediaDirName]?.fileWrappers {
            for (name, fw) in media {
                guard let bytes = fw.regularFileContents else { continue }
                let dst = ProjectMediaCache.directory.appendingPathComponent(name)
                if !FileManager.default.fileExists(atPath: dst.path) { try? bytes.write(to: dst) }
            }
        }
    }

    /// Capture a value snapshot on the main actor; SwiftUI serialises it off-thread.
    func snapshot(contentType: UTType) throws -> ClipProject {
        var snap = project
        snap.modifiedAt = Date()
        return snap
    }

    /// Write the package: a directory wrapper (timeline.json + an optional media/ subdir).
    ///
    /// CRASH-SAFETY (2026-06-24): build a FRESH directory wrapper every save — NEVER mutate
    /// `configuration.existingFile`. That wrapper is owned by AppKit/SwiftUI and may be the
    /// same instance handed back across autosaves; calling `addFileWrapper`/`removeFileWrapper`
    /// on it during a write crashes/corrupts (the bug behind "saving crashes the app"). The
    /// package is small (timeline JSON + music/voiceover only — archive.org video stays a
    /// remote reference, Rule 2b), so rebuilding it wholesale each save is cheap and safe.
    nonisolated func fileWrapper(snapshot: ClipProject,
                                 configuration: WriteConfiguration) throws -> FileWrapper {
        let data = try Self.encoder.encode(snapshot)
        let timeline = FileWrapper(regularFileWithContents: data)
        timeline.preferredFilename = Self.timelineFileName

        var children: [String: FileWrapper] = [Self.timelineFileName: timeline]
        // The saved copy stands in for a file the cache has lost (macOS may
        // purge Library/Caches while the project is open).
        let existing = configuration.existingFile.flatMap { $0.isDirectory ? $0.fileWrappers : nil }
        let saved = existing?[Self.mediaDirName]?.fileWrappers
        if let media = Self.mediaWrapper(for: snapshot, saved: saved) { children[Self.mediaDirName] = media }
        return FileWrapper(directoryWithFileWrappers: children)
    }

    /// A fresh `media/` directory wrapper holding the project's referenced media (music /
    /// voiceover), copied by value from the working cache so the edit travels with the project.
    /// `Set` dedups names so a music==voiceover filename can't collide on `preferredFilename`.
    nonisolated private static func mediaWrapper(for project: ClipProject,
                                                 saved: [String: FileWrapper]?) -> FileWrapper? {
        let names = Set(project.timeline.audioClips.map(\.fileName))
        guard !names.isEmpty else { return nil }
        var children: [String: FileWrapper] = [:]
        for name in names {
            let url = ProjectMediaCache.directory.appendingPathComponent(name)
            if let bytes = (try? Data(contentsOf: url)) ?? saved?[name]?.regularFileContents {
                let fw = FileWrapper(regularFileWithContents: bytes)
                fw.preferredFilename = name
                children[name] = fw
            }
        }
        return children.isEmpty ? nil : FileWrapper(directoryWithFileWrappers: children)
    }

    nonisolated static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]   // diffable project files
        e.dateEncodingStrategy = .iso8601
        return e
    }
    nonisolated static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
#endif
