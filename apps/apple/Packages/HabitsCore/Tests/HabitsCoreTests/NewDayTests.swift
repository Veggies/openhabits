import Foundation
import Observation
import Testing

@testable import HabitsCore

/// Counts calls from callbacks that may be `@Sendable`.
private final class Count: @unchecked Sendable {
    var value = 0
}

/// When midnight passes with the app open, nothing in the data changes,
/// so the screens need telling that "Today" has moved on.
@MainActor @Suite struct NewDay {
    @Test func screensMoveOnWhenADayStarts() throws {
        let store = try LocalStore()
        // Just before midnight.
        var now = Days.parse("2026-11-18")!.addingTimeInterval(24 * 3600 - 5)
        let repo = Repo(store: store, clock: { now })
        _ = repo.createHabit(["name": "Read"])
        let redrawn = Count()
        let reminders = Count()
        store.onChange = { reminders.value += 1 }
        // What a screen showing the habits would watch.
        withObservationTracking { _ = repo.habits } onChange: { redrawn.value += 1 }

        #expect(!repo.checkNewDay())
        #expect(redrawn.value == 0)

        now = now.addingTimeInterval(10)
        #expect(repo.checkNewDay())
        #expect(redrawn.value == 1)
        // Reminders are worked out again for the new day too.
        #expect(reminders.value == 1)
        #expect(repo.today == Days.parse("2026-11-19")!)

        // Only once per day.
        #expect(!repo.checkNewDay())
        #expect(reminders.value == 1)
    }
}
