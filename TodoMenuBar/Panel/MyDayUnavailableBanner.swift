import SwiftUI

/// Above the tasks while they stand in for My Day, which could not be read
/// (design.md §3.1, §4.4): the panel lists the tasks due today and overdue
/// until the feed works again. Not shown when the person chose those tasks
/// in the settings.
struct MyDayUnavailableBanner: View {
    var body: some View {
        Label {
            Text("My Day is unavailable: showing tasks by due date", comment: "Banner above the tasks: Microsoft To Do's My Day could not be read, so the panel lists the tasks due today and overdue instead.")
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
    MyDayUnavailableBanner()
        .frame(width: 340)
}
