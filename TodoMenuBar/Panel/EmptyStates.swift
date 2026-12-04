import SwiftUI

/// What the list area says when My Day has no task at all (PLAN.md §3.1).
///
/// The mockup's second line, "Add your first task below.", comes with the
/// add field in step 4.3: until then there is nothing below to add with.
struct EmptyMyDay: View {
    var body: some View {
        Text("My Day is empty.", comment: "The panel when Microsoft To Do's My Day view holds no task today.")
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
    }
}

/// Above the completed tasks when none is left open (PLAN.md §3.1).
struct AllDone: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark.circle")
                .font(.title)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("All done for today!", comment: "The panel when every task of today is completed.")
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }
}

#Preview("My Day is empty") {
    EmptyMyDay()
        .frame(width: 340, height: 160)
}

#Preview("All done") {
    AllDone()
        .frame(width: 340)
}
