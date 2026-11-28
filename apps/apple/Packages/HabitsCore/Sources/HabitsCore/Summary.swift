import Foundation

/// Everything worth looking over, as plain JSON: for `openhabits summary`,
/// so a script or an AI agent can review how your habits are going without
/// reading the app's database. It only reads.
///
/// Names are spelled out for someone who hasn't seen the app: a habit's
/// "twoMinute" field is `startSmall` here, "stackAfter" is `afterI`.
@MainActor
extension Repo {
    public var summary: JSONValue {
        let now = clock()
        let today = self.today
        let habits = self.habits
        var out: [String: JSONValue] = [
            "about": .string("Your OpenHabits data on this device, as of \(Timestamp.format(now)). Habits are ones you're building or breaking; tasks are one-off to-dos. Each day shows as done (for a habit you're breaking, stayed clear), missed, day off (a planned rest that doesn't break a streak), not scheduled, or today (not checked in yet)."),
            "generatedAt": .string(Timestamp.format(now)),
            "today": .string(Days.key(today)),
            "weekStartsOn": weekStart == Days.monday ? "Monday" : "Sunday",
            "habits": .array(habits.map { habitSummary($0, today: today) }),
        ]

        let archived = store.table(Tables.habits)
            .map { Habit(id: $0.key, fields: $0.value) }
            .filter { $0.archived && !$0.deleted }
            .sorted { $0.order < $1.order }
        out["archivedHabits"] = .array(archived.map { ["id": .string($0.id), "name": .string($0.name)] })

        out["scorecard"] = .array(scorecard.map {
            ["text": .string($0.text), "rating": .string(Self.ratingNames[$0.rating] ?? "neutral")]
        })

        // The last eight weeks, newest first, with whatever was written.
        let thisWeek = Days.startOfWeek(today, firstDay: weekStart)
        let prompts = Dictionary(uniqueKeysWithValues: WeeklyReview.prompts.map { ($0.id, $0.text) })
        out["weeklyReviews"] = .array((0..<8).compactMap { i -> JSONValue? in
            let review = review(Days.add(thisWeek, -7 * i))
            let answers = review.answers.filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            guard !answers.isEmpty else { return nil }
            return [
                "weekOf": .string(review.id),
                "answers": .object(Dictionary(uniqueKeysWithValues: answers.map { (prompts[$0.key] ?? $0.key, .string($0.value)) })),
            ]
        })
        out["lastWeekReviewDue"] = .bool(lastWeekReviewDue)

        let weekAgo = Days.add(today, -6)
        let lastWeek = focusSessions.filter { $0.start >= weekAgo }
        out["focus"] = [
            "dailyGoal": .int(prefs.focusGoal),
            "sessionsToday": .int(tomatoesToday),
            "last7Days": ["sessions": .int(lastWeek.count), "minutes": .int(lastWeek.reduce(0) { $0 + $1.minutes })],
        ]
        out["rewards"] = [
            "tomatoesToSpendToday": .int(tomatoesToSpend),
            "list": .array(rewards.map { ["name": .string($0.name), "cost": .int($0.cost)] }),
        ]

        // Open tasks, and ones finished in the last two weeks.
        let recent = Days.add(today, -13)
        out["tasks"] = .array(tasks.filter { !$0.done || ($0.doneAt ?? .distantPast) >= recent }.map { t in
            [
                "id": .string(t.id),
                "title": .string(t.title),
                "due": t.due.map(JSONValue.string) ?? .null,
                "important": .bool(t.important),
                "urgent": .bool(t.urgent),
                "box": .string(taskQuadrant(t).label),
                "list": .string(taskGroup(t, today: today).label),
                "done": .bool(t.done),
                "doneAt": t.doneAt.map { .string(Timestamp.format($0)) } ?? .null,
            ]
        })
        return .object(out)
    }

    static let ratingNames = ["+": "good", "-": "bad", "=": "neutral"]
    static let dayNames = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    private func habitSummary(_ h: Habit, today: Date) -> JSONValue {
        let p = h.plan
        var plan: [String: JSONValue] = [:]
        let fields: [(String, String)] = [
            ("identity", p.identity), ("startSmall", p.twoMinute), ("afterI", p.stackAfter),
            ("location", p.location), ("bundleWith", p.bundle), ("reward", p.reward),
            ("makeItInvisible", p.invisible), ("makeItUnattractive", p.unattractive),
            ("makeItDifficult", p.difficult), ("makeItUnsatisfying", p.unsatisfying),
            ("contract", p.contract),
        ]
        for (name, value) in fields where !value.isEmpty { plan[name] = .string(value) }
        if !p.sizeHistory.isEmpty {
            plan["sizeHistory"] = .array(p.sizeHistory.map { ["version": .string($0.text), "since": .string($0.since)] })
        }

        let strength = strength(h)
        let week = record(h, end: today, days: 7)
        let month = record(h, end: today, days: 30)
        var out: [String: JSONValue] = [
            "id": .string(h.id),
            "name": .string(h.name),
            "kind": h.isQuit ? "breaking" : "building",
            "days": h.isQuit ? "every day"
                : .array(h.weekdays.sorted().map { .string(Self.dayNames[$0 - 1]) }),
            "time": p.time.isEmpty ? .null : .string(p.time),
            "plan": .object(plan),
            "startedOn": .string(Days.key(h.startDay)),
            "today": .string(dayStatus(h, today, today: today)),
            "strength": [
                "label": .string(strength.level.label),
                "done": .int(strength.done),
                "scheduled": .int(strength.scheduled),
                "about": "The last four weeks.",
            ],
            "last7Days": ["done": .int(week.done), "scheduled": .int(week.scheduled)],
            "last30Days": ["done": .int(month.done), "scheduled": .int(month.scheduled)],
            "totalCheckIns": .int(votes(h.id)),
            // The last two weeks, oldest first.
            "recentDays": .array((0..<14).reversed().compactMap { i -> JSONValue? in
                let day = Days.add(today, -i)
                guard day >= h.startDay else { return nil }
                return ["day": .string(Days.key(day)), "status": .string(dayStatus(h, day, today: today))]
            }),
        ]
        if h.isQuit {
            out["daysClear"] = .int(daysClean(h))
        } else {
            out["streak"] = .int(streak(h))
            out["missedLastTime"] = .bool(missedLastTime(h))
        }
        switch sizeSuggestion(h) {
        case .grow: out["sizeCheckIn"] = "It's been sticking. It may be ready to grow a little."
        case .shrink: out["sizeCheckIn"] = "It's been missed often. A smaller version may help for a while."
        case nil: break
        }
        return .object(out)
    }

    /// "done" ("stayed clear" for a habit being broken), "missed", "day
    /// off", "not scheduled", or "today" for today before it's checked in.
    private func dayStatus(_ h: Habit, _ day: Date, today: Date) -> String {
        if isOff(h.id, day) { return "day off" }
        if isDone(h.id, day) { return h.isQuit ? "stayed clear" : "done" }
        if !h.isScheduled(day) { return "not scheduled" }
        return day == today ? "today" : "missed"
    }
}
