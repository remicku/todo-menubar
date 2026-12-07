import Foundation
import Observation
import os

/// Proves that both access tokens work once signed in (PLAN.md step 2.5).
///
/// It reads the lists through Graph, and the settings show how many there
/// are; the same read fills the settings' "New tasks go to" (step 6.3). It
/// asks for a Substrate token, and writes the result to the log: in
/// Console.app, subsystem `com.remibrenaut.todomenubar`, the line reads
/// "substrate token ok" (Mode A) or "substrate token failed: …".
@MainActor
@Observable
public final class AccessCheck {
    /// Every To Do list of the account, built-in ones included, in Graph's
    /// order. `nil` until the check has run, or when Graph failed.
    public private(set) var lists: [TaskList]?

    /// How many To Do lists Graph returned, built-in ones included. `nil`
    /// until the check has run, or when Graph failed.
    public var listCount: Int? {
        lists?.count
    }
    /// Whether a Substrate token could be minted. `nil` until the check has run.
    public private(set) var substrateTokenWorks: Bool?

    private let graph: GraphAPI
    private let tokens: AccessTokenProvider

    /// The subsystem is the app's bundle identifier (decision 22), so that
    /// Console.app can show the app's lines alone. The messages hold no
    /// token and no URL (`summary(of:)`).
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "TodoCore",
        category: "AccessCheck"
    )

    public init(graph: GraphAPI, tokens: AccessTokenProvider) {
        self.graph = graph
        self.tokens = tokens
    }

    /// Runs both checks, one after the other. Each one fails on its own.
    public func run() async {
        lists = nil
        substrateTokenWorks = nil

        do {
            lists = try await graph.lists().map(TaskList.init(graph:))
            Self.logger.notice("graph lists ok")
        } catch {
            Self.logger.error("graph lists failed: \(Self.summary(of: error), privacy: .public)")
        }

        do {
            _ = try await tokens.token(for: .substrate)
            substrateTokenWorks = true
            Self.logger.notice("substrate token ok")
        } catch {
            substrateTokenWorks = false
            Self.logger.error("substrate token failed: \(Self.summary(of: error), privacy: .public)")
        }
    }

    /// An error as the log shows it: the case of the app's own errors (an
    /// OAuth error code, an HTTP status), only the code of a network or a
    /// file error. A `URLError` describes itself with the URL it failed on,
    /// and URLs hold list and task IDs; a `CocoaError` with the file's path,
    /// which holds the Mac's user name (the snapshot cache, step 3.5).
    // `nonisolated`: a pure function, which the providers' logs use too,
    // away from the main actor that the rest of the class lives on.
    nonisolated static func summary(of error: any Error) -> String {
        if let error = error as? URLError {
            return "URLError \(error.code.rawValue)"
        }
        if let error = error as? CocoaError {
            return "CocoaError \(error.code.rawValue)"
        }
        return String(describing: error)
    }
}
