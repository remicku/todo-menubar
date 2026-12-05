import SwiftUI
import TodoCore

/// The dot and the words at the bottom of the panel (PLAN.md §3.1): whether
/// the tasks shown are fresh. `SyncEngine` decides the state
/// (`TodayStore.status`); this view only says it.
///
/// | State          | Dot    | Text                            |
/// | -------------- | ------ | ------------------------------- |
/// | synced         | green  | Synced 12 sec. ago              |
/// | syncing        | dashed | Syncing…                        |
/// | offline        | grey   | Offline                         |
/// | failing        | orange | Error · retrying in 30 sec.     |
/// | stalled        | orange | Last sync: 12 min. ago          |
/// | signInRequired | red    | Sign-in required                |
///
/// Nothing at all while idle: nobody is signed in, and the panel says so.
/// "Sign-in required" is a button: a click opens the settings, where the
/// person signs in again (step 4.5).
struct SyncIndicator: View {
    let status: SyncStatus
    /// Opens the settings, from "Sign-in required".
    let openSettings: () -> Void

    /// The state on screen. It follows `status` at once, except in one case:
    /// a refresh that starts after a success shows "Syncing…" only once it
    /// has lasted a second. With the panel open the app reads the feed every
    /// 15 s and the answer takes about 50 ms, so the words would otherwise
    /// flash at each poll.
    @State private var shown: SyncStatus

    init(status: SyncStatus, openSettings: @escaping () -> Void = {}) {
        self.status = status
        self.openSettings = openSettings
        _shown = State(initialValue: status)
    }

    private let timeText = TimeText(locale: AppConfig.interfaceLocale, calendar: .current)

    var body: some View {
        // Redrawn every second, so that "12 sec. ago" counts. SwiftUI pauses
        // the timeline while the panel is closed.
        TimelineView(.periodic(from: .now, by: 1)) { context in
            content(now: context.date)
        }
        .font(.caption)
        .lineLimit(1)
        // Rather than cut the end off (the time), a text slightly too long
        // for the bottom bar is drawn a little smaller.
        .minimumScaleFactor(0.85)
        // `.task(id:)` starts again, and cancels the previous run, each time
        // `status` changes; it also stops when the view goes away.
        .task(id: status) {
            if status == .syncing, case .synced = shown {
                // A cancelled sleep throws: a newer state came meanwhile.
                guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            }
            shown = status
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        switch shown {
        case .idle:
            EmptyView()
        case .syncing:
            HStack(spacing: 5) {
                Image(systemName: "circle.dashed")
                    .imageScale(.small)
                    .accessibilityHidden(true)
                Text("Syncing…", comment: "Sync indicator: the app is asking Microsoft To Do for today's tasks.")
            }
            .foregroundStyle(.secondary)
        case .synced(let date):
            dot(.green) {
                Text("Synced \(timeText.relative(date, now: now))", comment: "Sync indicator: the tasks shown are fresh. %@ is how long ago, for instance \"12 sec. ago\", or \"now\".")
            }
        case .offline:
            dot(.gray) {
                Text("Offline", comment: "Sync indicator: the Mac has no network connection.")
            }
        case .failing(let nextTry):
            dot(.orange) {
                // A try that is due says "now", never "1 sec. ago".
                Text("Error · retrying \(timeText.relative(max(nextTry, now), now: now))", comment: "Sync indicator: the last sync failed. %@ is when the app tries again, for instance \"in 30 sec.\", or \"now\".")
            }
        case .stalled(let lastSuccess):
            // The watchdog (§4.5): online, and nothing has worked for ten
            // minutes. Says since when, so that the orange means "stale".
            dot(.orange) {
                if let lastSuccess {
                    // The same words as in the settings (§3.3).
                    Text("Last sync: \(timeText.relative(lastSuccess, now: now))", comment: "%@ is how long ago the app last synced with Microsoft To Do, for instance \"12 sec. ago\".")
                } else {
                    Text("Not synced yet", comment: "Sync indicator: for ten minutes or more, no sync with Microsoft To Do has worked since the app started.")
                }
            }
        case .signInRequired:
            Button(action: openSettings) {
                dot(.red) {
                    Text("Sign-in required", comment: "Microsoft no longer accepts the app's sign-in: the person must sign in again in the settings. Shown by the sync indicator, and in the settings.")
                }
            }
            // The look of the other states, without a button's bezel.
            .buttonStyle(.plain)
            .help(Text("Open the settings to sign in again", comment: "Tooltip of the sync indicator when it says \"Sign-in required\": a click opens the settings."))
            .accessibilityHint(Text("Open the settings to sign in again", comment: "Tooltip of the sync indicator when it says \"Sign-in required\": a click opens the settings."))
        }
    }

    /// A coloured dot before the text. The colour repeats what the words
    /// say, so VoiceOver reads the words only.
    private func dot(_ color: Color, @ViewBuilder text: () -> some View) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "circle.fill")
                .foregroundStyle(color)
                .imageScale(.small)
                .accessibilityHidden(true)
            text()
                .foregroundStyle(.secondary)
        }
    }
}

#Preview("Every state") {
    let now = Date.now
    VStack(alignment: .leading, spacing: 8) {
        SyncIndicator(status: .synced(at: now.addingTimeInterval(-12)))
        SyncIndicator(status: .syncing)
        SyncIndicator(status: .offline)
        SyncIndicator(status: .failing(nextTry: now.addingTimeInterval(30)))
        SyncIndicator(status: .stalled(lastSuccess: now.addingTimeInterval(-12 * 60)))
        SyncIndicator(status: .stalled(lastSuccess: nil))
        SyncIndicator(status: .signInRequired)
    }
    .padding()
}
