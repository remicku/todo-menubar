import Foundation
import os

/// The changes made in the panel that Microsoft has not confirmed yet, kept
/// in `outbox.json` so that a quit, a crash or a restart loses none of them
/// (PLAN.md §4.6, step 4.4).
///
/// `TodayStore` owns the file, as it owns `snapshot.json`: it saves the
/// operations each time they change, on the main actor, and reads them back
/// at launch. One writer on one actor cannot save an older queue over a
/// newer one.
///
/// Unlike the snapshot, this is not a cache: the file is the only copy of a
/// tick made offline. A file that cannot be read is still deleted, since
/// the app can do nothing with it, and the loss is logged.
public struct Outbox: Sendable {
    /// `outbox.json` in the folder given to `init`.
    public let fileURL: URL

    /// The subsystem is the app's bundle identifier (decision 22). Lines hold
    /// no title and no path: the path names the Mac's user.
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "TodoCore",
        category: "Outbox"
    )

    /// - Parameter directory: the app passes the folder of `snapshot.json`;
    ///   tests pass a temporary one. It is created on the first save.
    public init(directory: URL) {
        fileURL = directory.appending(path: "outbox.json", directoryHint: .notDirectory)
    }

    /// The operations saved, oldest first; none when there is no file. A file
    /// that cannot be read or decoded is deleted.
    public func load() -> [PendingOperation] {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        } catch {
            Self.logger.error("outbox unreadable, deleted: changes not sent are lost")
            try? delete()
            return []
        }
        do {
            // Dates keep the default encoding, a number of seconds, as in
            // `snapshot.json`.
            return try JSONDecoder().decode([PendingOperation].self, from: data)
        } catch {
            // Corrupt, or written by an older version of `PendingOperation`.
            Self.logger.error("outbox undecodable, deleted: changes not sent are lost")
            try? delete()
            return []
        }
    }

    /// Replaces the saved operations. With none left, the file is deleted:
    /// no file means nothing waits to be sent. `.atomic` writes a temporary
    /// file and renames it, so a crash never leaves half a file.
    public func save(_ operations: [PendingOperation]) throws {
        guard !operations.isEmpty else {
            try delete()
            return
        }
        let data = try JSONEncoder().encode(operations)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: fileURL, options: .atomic)
    }

    /// Deletes the saved operations, at sign-out. No file is not an error.
    public func delete() throws {
        do {
            try FileManager.default.removeItem(at: fileURL)
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }
}
