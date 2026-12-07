import Foundation
import Testing
@testable import TodoCore

@Suite("Outbox")
struct OutboxTests {
    /// One operation of each kind, with every optional value set somewhere,
    /// and dates with fractions of a second.
    static let operations: [PendingOperation] = [
        PendingOperation(.complete(taskID: "fake-id-0002", listID: "fake-id-0001"), at: Date(timeIntervalSinceReferenceDate: 816_000_000.123)),
        PendingOperation(.uncomplete(taskID: "fake-id-0003", listID: "fake-id-0001"), at: Date(timeIntervalSinceReferenceDate: 816_000_001)),
        PendingOperation(
            .create(localID: "local:A", title: "Task 9", listID: "fake-id-0007"),
            at: Date(timeIntervalSinceReferenceDate: 816_000_002),
            maybeCreatedSince: Date(timeIntervalSinceReferenceDate: 816_000_003.5)
        ),
        PendingOperation(
            .create(localID: "local:B", title: "Task 10", created: TaskAddress(taskID: "fake-id-0045", listID: "fake-id-0001")),
            at: Date(timeIntervalSinceReferenceDate: 816_000_004)
        ),
        PendingOperation(.addToMyDay(taskID: "fake-id-0046", listID: "fake-id-0007"), at: Date(timeIntervalSinceReferenceDate: 816_000_005)),
    ]

    @Test("Operations read back are the ones saved, in order, to the last fraction of a second")
    func roundTrip() throws {
        let folder = TemporaryDirectory()
        let outbox = Outbox(directory: folder.url)

        try outbox.save(Self.operations)

        #expect(outbox.load() == Self.operations)
        #expect(folder.fileNames == ["outbox.json"])
    }

    @Test("A file saved before new tasks had a list reads them as going to the default list")
    func beforeLists() throws {
        let folder = TemporaryDirectory()
        let outbox = Outbox(directory: folder.url)
        // As step 4.4 wrote a create: no `listID`.
        let file = """
            [{"id":"00000000-0000-0000-0000-000000000001","date":816000002,\
            "change":{"create":{"localID":"local:A","title":"Task 9"}}},\
            {"id":"00000000-0000-0000-0000-000000000002","date":816000004,\
            "change":{"create":{"localID":"local:B","title":"Task 10",\
            "created":{"taskID":"fake-id-0045","listID":"fake-id-0001"}}}}]
            """
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        try Data(file.utf8).write(to: outbox.fileURL)

        #expect(outbox.load().map(\.change) == [
            .create(localID: "local:A", title: "Task 9", listID: nil),
            .create(localID: "local:B", title: "Task 10", listID: nil, created: TaskAddress(taskID: "fake-id-0045", listID: "fake-id-0001")),
        ])
    }

    @Test("No file: nothing to send, no error, and the folder need not exist")
    func noFile() throws {
        let folder = TemporaryDirectory()
        let outbox = Outbox(directory: folder.url)

        #expect(outbox.load().isEmpty)
        try outbox.delete()
    }

    @Test("Saving none deletes the file")
    func saveNone() throws {
        let folder = TemporaryDirectory()
        let outbox = Outbox(directory: folder.url)
        try outbox.save(Self.operations)

        try outbox.save([])

        #expect(folder.fileNames.isEmpty)
        #expect(outbox.load().isEmpty)
    }

    @Test("A file that cannot be decoded is ignored and deleted", arguments: [
        "not json at all",
        "",
        // Valid JSON, but not a list of operations.
        "{}",
        // A change the app does not know: a file of another version.
        #"[{"id":"9C1F5D4E-6B1A-4E36-9D1B-3F0C2A7E5B11","change":{"star":{"taskID":"x"}},"date":0}]"#,
    ])
    func corruptFile(content: String) throws {
        let folder = TemporaryDirectory()
        let outbox = Outbox(directory: folder.url)
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        try Data(content.utf8).write(to: outbox.fileURL)

        #expect(outbox.load().isEmpty)
        #expect(folder.fileNames.isEmpty)
    }
}
