import Foundation
import os

/// The last snapshot, kept in `snapshot.json` so that the panel has content
/// as soon as the app launches (PLAN.md §4.5, step 3.5).
///
/// A cache, never a source of truth (decision 3): a file that cannot be read
/// is deleted and forgotten, and the next refresh writes a new one. The
/// methods are synchronous: the file holds a few dozen tasks, and §4.5 asks
/// for the launch read to be synchronous.
public struct SnapshotStore: Sendable {
    /// `snapshot.json` in the folder given to `init`.
    public let fileURL: URL

    /// The subsystem is the app's bundle identifier (decision 22). Lines hold
    /// no title and no path: the path names the Mac's user.
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "TodoCore",
        category: "SnapshotStore"
    )

    /// - Parameter directory: the app passes a folder in Application Support;
    ///   tests pass a temporary one. It is created on the first save.
    public init(directory: URL) {
        fileURL = directory.appending(path: "snapshot.json", directoryHint: .notDirectory)
    }

    /// The saved snapshot, or `nil` when there is none. A file that cannot be
    /// read or decoded is deleted.
    public func load() -> TodaySnapshot? {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            Self.logger.error("snapshot unreadable, deleted")
            try? delete()
            return nil
        }
        do {
            // Dates keep the default encoding, a number of seconds: exact,
            // where ISO 8601 text would drop part of the fractions that
            // `myDayOrder` sorts on.
            return try JSONDecoder().decode(TodaySnapshot.self, from: data)
        } catch {
            // Corrupt, or written by an older version of the models.
            Self.logger.error("snapshot undecodable, deleted")
            try? delete()
            return nil
        }
    }

    /// Replaces the saved snapshot. `.atomic` writes a temporary file and
    /// renames it, so a crash never leaves half a file.
    public func save(_ snapshot: TodaySnapshot) throws {
        let data = try JSONEncoder().encode(snapshot)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: fileURL, options: .atomic)
    }

    /// Deletes the saved snapshot, at sign-out. No file is not an error.
    public func delete() throws {
        do {
            try FileManager.default.removeItem(at: fileURL)
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }
}
