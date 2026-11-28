import Foundation

/// The `openhabits` commands, for scripts and AI agents: `summary` to look
/// over everything, and commands that check in, plan habits and manage
/// tasks. Changes go through the same `Repo` methods the app's buttons use,
/// so the rules are the same and they sync like any other edit. Matches
/// apps/client/lib/cli.dart.
public enum Commands {
    public static let help = """
        OpenHabits, from the command line. Commands read and change this \
        computer's copy of your data, and changes sync to your server like \
        anything you tap in the app. If the app is open, it shows them within \
        a couple of seconds.

        Look things over:
          openhabits summary
              Everything as JSON: each habit with its plan, streak, recent days \
        and how it's going, plus the scorecard, weekly reviews, focus sessions, \
        rewards and tasks.

        Habits (name a habit by its name, part of its name, or its id):
          openhabits check HABIT [--day DAY]
              Check in. For a habit you're breaking, this means you stayed clear.
          openhabits uncheck HABIT [--day DAY]
          openhabits day-off HABIT [--day DAY] [--undo]
              A planned rest that doesn't break the streak.
          openhabits add-habit NAME [--break] [--days DAYS] [--time HH:MM] [PLAN]
          openhabits edit-habit HABIT [--name NAME] [--days DAYS] [--time HH:MM|none] [PLAN]
          openhabits archive-habit HABIT

          PLAN can be any of: --identity "a reader" (who you want to become), \
        --start-small "Read one page", --after "pour my coffee" (what it \
        follows), --location "the armchair", --bundle-with TEXT, --reward TEXT, \
        and for a habit you're breaking: --make-it-invisible, \
        --make-it-unattractive, --make-it-difficult, --make-it-unsatisfying, \
        --contract.
          DAYS is a list like mon,wed,fri, or every-day, weekdays or weekends.
          DAY is today, yesterday, tomorrow or a date like 2026-12-04.

        Tasks (name a task by its title, part of it, or its id):
          openhabits add-task TITLE [--due DAY] [--important] [--urgent]
          openhabits edit-task TASK [--title TITLE] [--due DAY|none] \
        [--important yes|no] [--urgent yes|no]
          openhabits done-task TASK
          openhabits reopen-task TASK
          openhabits delete-task TASK

        Reflect:
          openhabits add-scorecard TEXT [--rating good|bad|neutral]
          openhabits review QUESTION ANSWER [--week DAY]
              QUESTION is went-well, didnt-go-well, improve or identity. \
        Writes your answer for the week containing DAY (this week if left out).

        Every change prints what it did as JSON. If something can't be done, \
        it says why and nothing changes.

          openhabits help
              This help.

        """

    /// Every command that uses your data (everything but help).
    public static let names: Set<String> = [
        "summary", "check", "uncheck", "day-off", "add-habit", "edit-habit", "archive-habit",
        "add-task", "edit-task", "done-task", "reopen-task", "delete-task", "add-scorecard", "review",
    ]

    public struct Outcome: Sendable {
        public let status: Int32
        public let output: String
        public let error: String
    }

    /// Runs `args` against `repo`.
    @MainActor
    public static func run(_ args: [String], repo: Repo) -> Outcome {
        guard let command = args.first else { return fail(help, status: 2) }
        do {
            var a = Args(Array(args.dropFirst()))
            let result: JSONValue
            switch command {
            case "help", "--help": return Outcome(status: 0, output: help, error: "")
            case "summary": result = repo.summary
            case "check", "uncheck":
                let h = try habit(a.positional("a habit"), repo)
                let day = try a.day("--day", repo) ?? repo.today
                try a.done()
                repo.setDone(h.id, day, command == "check")
                result = changed(command == "check"
                    ? (h.isQuit ? "Marked \(h.name) as clear on \(Days.key(day))." : "Checked in \(h.name) for \(Days.key(day)).")
                    : "Undid \(h.name)'s check-in for \(Days.key(day)).",
                    ["habit": .string(h.name), "day": .string(Days.key(day))])
            case "day-off":
                let h = try habit(a.positional("a habit"), repo)
                let day = try a.day("--day", repo) ?? repo.today
                let undo = a.flag("--undo")
                try a.done()
                if !undo && repo.isDone(h.id, day) {
                    throw Problem("\(h.name) is already checked in on \(Days.key(day)), so it can't have that day off.")
                }
                repo.setOff(h.id, day, !undo)
                result = changed(undo ? "\(h.name) no longer has \(Days.key(day)) off." : "\(h.name) has \(Days.key(day)) off.",
                    ["habit": .string(h.name), "day": .string(Days.key(day))])
            case "add-habit":
                let name = try a.positional("a name")
                var fields: Fields = ["name": .string(name)]
                if a.flag("--break") { fields["kind"] = "quit" }
                if let days = try a.days() { fields["weekdays"] = days }
                if let time = try a.time() { fields["time"] = time }
                for (k, v) in try a.plan(existing: nil, repo) { fields[k] = v }
                try a.done()
                let id = repo.createHabit(fields)
                result = changed("Added \(name).", ["id": .string(id), "habit": .string(name)])
            case "edit-habit":
                let h = try habit(a.positional("a habit"), repo)
                var fields: Fields = [:]
                if let name = a.value("--name") { fields["name"] = .string(name) }
                if let days = try a.days() { fields["weekdays"] = days }
                if let time = try a.time() { fields["time"] = time }
                for (k, v) in try a.plan(existing: h, repo) { fields[k] = v }
                try a.done()
                guard !fields.isEmpty else { throw Problem("Say what to change, for example --start-small \"Read ten pages\".", usage: true) }
                repo.updateHabit(h.id, fields)
                result = changed("Updated \(h.name).", ["id": .string(h.id), "changed": .array(fields.keys.sorted().map(JSONValue.string))])
            case "archive-habit":
                let h = try habit(a.positional("a habit"), repo)
                try a.done()
                repo.updateHabit(h.id, ["archived": true])
                result = changed("Archived \(h.name).", ["id": .string(h.id)])
            case "add-task":
                let title = try a.positional("a title")
                let due = try a.day("--due", repo)
                let important = a.flag("--important"), urgent = a.flag("--urgent")
                try a.done()
                let id = repo.addTask(title: title, due: due, important: important, urgent: urgent)
                result = changed("Added the task \(title).", ["id": .string(id), "task": .string(title)])
            case "edit-task":
                let t = try task(a.positional("a task"), repo)
                let title = a.value("--title") ?? t.title
                var due = t.due.flatMap(Days.parse)
                if let d = a.value("--due") { due = d == "none" ? nil : try parseDay(d, repo) }
                let important = try a.yesNo("--important") ?? t.important
                let urgent = try a.yesNo("--urgent") ?? t.urgent
                try a.done()
                repo.updateTask(t.id, title: title, due: due, important: important, urgent: urgent)
                result = changed("Updated the task \(title).", ["id": .string(t.id)])
            case "done-task", "reopen-task":
                let t = try task(a.positional("a task"), repo)
                try a.done()
                repo.setTaskDone(t.id, command == "done-task")
                result = changed(command == "done-task" ? "Ticked off \(t.title)." : "Reopened \(t.title).", ["id": .string(t.id)])
            case "delete-task":
                let t = try task(a.positional("a task"), repo)
                try a.done()
                repo.deleteTask(t.id)
                result = changed("Deleted the task \(t.title).", ["id": .string(t.id)])
            case "add-scorecard":
                let text = try a.positional("the habit to add")
                let rating = try a.value("--rating").map(parseRating) ?? "="
                try a.done()
                repo.addScorecardItem(text)
                if let item = repo.scorecard.last, rating != "=" { repo.rateScorecardItem(item.id, rating) }
                result = changed("Added \(text) to your scorecard.", ["text": .string(text)])
            case "review":
                let question = try a.positional("a question")
                guard let prompt = reviewPrompts[question] else {
                    throw Problem("“\(question)” isn't a review question. Use went-well, didnt-go-well, improve or identity.", usage: true)
                }
                let answer = try a.positional("your answer")
                let day = try a.day("--week", repo) ?? repo.today
                try a.done()
                repo.saveReview(day, prompt: prompt, answer: answer)
                result = changed("Saved your answer for the week of \(repo.review(day).id).", ["weekOf": .string(repo.review(day).id)])
            default:
                return fail("“\(command)” isn't an OpenHabits command.\n\n\(help)", status: 2)
            }
            return Outcome(status: 0, output: encode(result), error: "")
        } catch let p as Problem {
            return fail(p.message + (p.usage ? "\nRun openhabits help to see every command." : ""), status: p.usage ? 2 : 1)
        } catch {
            return fail("\(error)", status: 1)
        }
    }

    static let reviewPrompts = [
        "went-well": "wentWell", "wentWell": "wentWell",
        "didnt-go-well": "didntGoWell", "didntGoWell": "didntGoWell",
        "improve": "improve", "identity": "identity",
    ]

    static func changed(_ message: String, _ extra: [String: JSONValue]) -> JSONValue {
        var o = extra
        o["ok"] = true
        o["message"] = .string(message)
        return .object(o)
    }

    static func fail(_ message: String, status: Int32) -> Outcome {
        Outcome(status: status, output: "", error: message.hasSuffix("\n") ? message : message + "\n")
    }

    public static func encode(_ value: JSONValue) -> String {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return String(decoding: (try? e.encode(value)) ?? Data(), as: UTF8.self) + "\n"
    }

    struct Problem: Error {
        let message: String
        var usage = false
        init(_ message: String, usage: Bool = false) {
            self.message = message
            self.usage = usage
        }
    }

    /// An active habit by id, exact name, or a name containing `text`.
    @MainActor
    static func habit(_ text: String, _ repo: Repo) throws -> Habit {
        try pick(text, repo.habits, name: \.name, id: \.id, kind: "habit")
    }

    /// A task (open or finished) by id, exact title, or a title containing
    /// `text`. An id or exact title always wins over a partial match, and
    /// when finished and open tasks share a title, the open one wins.
    @MainActor
    static func task(_ text: String, _ repo: Repo) throws -> TaskItem {
        let all = repo.tasks
        if let byId = all.first(where: { $0.id == text }) { return byId }
        let exact = all.filter { $0.title.lowercased() == text.lowercased() }
        let open = exact.filter { !$0.done }
        if open.count == 1 { return open[0] }
        if open.isEmpty && exact.count == 1 { return exact[0] }
        if !exact.isEmpty { return try pick(text, open.isEmpty ? exact : open, name: \.title, id: \.id, kind: "task") }
        return try pick(text, all, name: \.title, id: \.id, kind: "task")
    }

    static func pick<T>(_ text: String, _ items: [T], name: KeyPath<T, String>, id: KeyPath<T, String>, kind: String) throws -> T {
        if let byId = items.first(where: { $0[keyPath: id] == text }) { return byId }
        let lower = text.lowercased()
        let exact = items.filter { $0[keyPath: name].lowercased() == lower }
        if exact.count == 1 { return exact[0] }
        let partial = exact.isEmpty ? items.filter { $0[keyPath: name].lowercased().contains(lower) } : exact
        if partial.count == 1 { return partial[0] }
        if partial.isEmpty { throw Problem("There's no \(kind) called “\(text)”.") }
        let names = partial.map { "“\($0[keyPath: name])” (\($0[keyPath: id]))" }.joined(separator: ", ")
        throw Problem("“\(text)” matches more than one \(kind): \(names). Use more of the name, or the id.")
    }

    @MainActor
    static func parseDay(_ text: String, _ repo: Repo) throws -> Date {
        switch text.lowercased() {
        case "today": return repo.today
        case "yesterday": return Days.add(repo.today, -1)
        case "tomorrow": return Days.add(repo.today, 1)
        default:
            guard let d = Days.parse(text), Days.key(d) == text else {
                throw Problem("“\(text)” isn't a day. Use today, yesterday, tomorrow or a date like 2026-12-04.", usage: true)
            }
            return d
        }
    }

    static func parseRating(_ text: String) throws -> String {
        switch text.lowercased() {
        case "good", "+": return "+"
        case "bad", "-": return "-"
        case "neutral", "=": return "="
        default: throw Problem("“\(text)” isn't a rating. Use good, bad or neutral.", usage: true)
        }
    }

    /// The arguments after the command: plain words in order, and options.
    struct Args {
        var words: [String] = []
        var options: [String: String] = [:]
        var flags: Set<String> = []

        static let valueOptions = Set([
            "--day", "--due", "--week", "--days", "--time", "--name", "--title", "--rating",
            "--important", "--urgent",
        ]).union(planOptions.keys)
        static let planOptions = [
            "--identity": "identity", "--start-small": "twoMinute", "--after": "stackAfter",
            "--location": "location", "--bundle-with": "bundle", "--reward": "reward",
            "--make-it-invisible": "invisible", "--make-it-unattractive": "unattractive",
            "--make-it-difficult": "difficult", "--make-it-unsatisfying": "unsatisfying",
            "--contract": "contract",
        ]
        /// Options that are a switch on their own for add-task, and take
        /// yes or no for edit-task.
        static let switches: Set<String> = ["--break", "--undo", "--important", "--urgent"]

        init(_ args: [String]) {
            var i = 0
            while i < args.count {
                let a = args[i]
                if a.hasPrefix("--") {
                    let next = i + 1 < args.count ? args[i + 1] : nil
                    let takesValue = Self.valueOptions.contains(a) && !Self.switches.contains(a)
                        || Self.switches.contains(a) && Self.valueOptions.contains(a)
                            && ["yes", "no"].contains(next?.lowercased() ?? "")
                    if takesValue, let next {
                        options[a] = next
                        i += 2
                        continue
                    }
                    flags.insert(a)
                } else {
                    words.append(a)
                }
                i += 1
            }
        }

        mutating func positional(_ what: String) throws -> String {
            guard !words.isEmpty else { throw Problem("Say \(what).", usage: true) }
            return words.removeFirst()
        }

        mutating func value(_ name: String) -> String? { options.removeValue(forKey: name) }

        mutating func flag(_ name: String) -> Bool { flags.remove(name) != nil }

        mutating func yesNo(_ name: String) throws -> Bool? {
            if flags.remove(name) != nil { return true }
            guard let v = options.removeValue(forKey: name) else { return nil }
            switch v.lowercased() {
            case "yes", "true": return true
            case "no", "false": return false
            default: throw Problem("\(name) takes yes or no.", usage: true)
            }
        }

        @MainActor
        mutating func day(_ name: String, _ repo: Repo) throws -> Date? {
            try value(name).map { try parseDay($0, repo) }
        }

        mutating func days() throws -> JSONValue? {
            guard let text = value("--days") else { return nil }
            let names = ["mon": 1, "tue": 2, "wed": 3, "thu": 4, "fri": 5, "sat": 6, "sun": 7]
            var set: [Int]
            switch text.lowercased() {
            case "every-day", "everyday", "daily": set = [1, 2, 3, 4, 5, 6, 7]
            case "weekdays": set = [1, 2, 3, 4, 5]
            case "weekends": set = [6, 7]
            default:
                set = try text.lowercased().split(separator: ",").map { part in
                    guard let n = names[String(part.trimmingCharacters(in: .whitespaces).prefix(3))] else {
                        throw Problem("“\(part)” isn't a day of the week. Use a list like mon,wed,fri.", usage: true)
                    }
                    return n
                }
            }
            return .array(Array(Set(set)).sorted().map(JSONValue.int))
        }

        mutating func time() throws -> JSONValue? {
            guard let text = value("--time") else { return nil }
            if text == "none" { return "" }
            let pieces = text.split(separator: ":", omittingEmptySubsequences: false)
            let parts = pieces.compactMap { Int($0) }
            guard pieces.count == 2, parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else {
                throw Problem("“\(text)” isn't a time. Use 24-hour time like 07:30 or 21:00, or none.", usage: true)
            }
            return .string(String(format: "%02d:%02d", parts[0], parts[1]))
        }

        /// The plan fields given, ready to save. A new small version on an
        /// existing habit is saved as a resize, so its history is kept.
        @MainActor
        mutating func plan(existing: Habit?, _ repo: Repo) throws -> Fields {
            var fields: Fields = [:]
            for (option, field) in Self.planOptions {
                guard let text = value(option) else { continue }
                if field == "twoMinute", let h = existing {
                    for (k, v) in repo.resizeFields(h, to: text) { fields[k] = v }
                } else {
                    fields[field] = .string(HabitPlan.tidy(field, text))
                }
            }
            return fields
        }

        /// Fails if anything was given that the command doesn't use.
        func done() throws {
            let extra = words.map { "“\($0)”" } + options.keys.sorted() + flags.sorted()
            guard extra.isEmpty else {
                throw Problem("This command doesn't use \(extra.joined(separator: ", ")).", usage: true)
            }
        }
    }
}
