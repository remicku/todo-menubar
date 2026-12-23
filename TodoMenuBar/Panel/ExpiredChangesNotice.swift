import SwiftUI

/// Above the tasks when changes made in the panel were given up because
/// they could not reach Microsoft within 24 hours (design.md §4.6): a tick or
/// a new task the row no longer shows. The panel shows it until it closes
/// (`TodayStore.acknowledgeExpiredChanges()`).
struct ExpiredChangesNotice: View {
    var body: some View {
        Label {
            Text("A change older than 24 hours could not be sent", comment: "Notice above the tasks: a change made in the panel (a tick, a new task) could not reach Microsoft within 24 hours, and the app gave it up.")
                // The panel takes its content's natural size, one line for
                // a text: this lets it wrap instead, so that a longer
                // translation is not cut.
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

#Preview {
    ExpiredChangesNotice()
        .frame(width: 340)
}
