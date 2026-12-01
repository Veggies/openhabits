import Foundation
import Testing

@testable import HabitsCore

@Suite struct CheerLines {
    func habit(_ fields: Fields = [:]) -> Habit {
        Habit(id: "h", fields: ["name": "Read"].merging(fields) { _, b in b })
    }

    @Test func aStreakIsAVoteForWhoYouWantToBe() {
        let h = habit(["identity": "a reader"])
        #expect(Cheer.line(for: h, streak: 6, missedBefore: false)
            == "6 days in a row. That's one more vote for being a reader.")
    }

    @Test func withoutAnIdentityItStillSaysWellDone() {
        #expect(Cheer.line(for: habit(), streak: 4, missedBefore: false) == "4 days in a row. Nice work.")
    }

    @Test func theFirstDayAndAWeekAreCalledOut() {
        let h = habit(["identity": "a reader"])
        #expect(Cheer.line(for: h, streak: 1, missedBefore: false)
            == "Day one is done. Every streak starts with this one.")
        #expect(Cheer.line(for: h, streak: 7, missedBefore: false)
            == "A whole week in a row. You really are a reader now.")
        #expect(Cheer.line(for: h, streak: 30, missedBefore: false)
            == "30 days in a row. That's who you are now.")
    }

    @Test func comingBackAfterAMissIsPraised() {
        #expect(Cheer.line(for: habit(), streak: 9, missedBefore: true)
            == "You missed last time, but you didn't miss twice in a row. That's the part that counts.")
        #expect(Cheer.line(for: habit(["kind": "quit"]), streak: 1, missedBefore: true)
            == "Yesterday wasn't clear, but today is. That's the part that counts.")
    }

    @Test func breakingAHabitCountsClearDays() {
        let h = habit(["kind": "quit"])
        #expect(Cheer.line(for: h, streak: 1, missedBefore: false)
            == "Your first clear day. Every streak starts with this one.")
        #expect(Cheer.line(for: h, streak: 5, missedBefore: false) == "5 clear days in a row. Keep going.")
    }

    @Test func identitiesWrittenAsSentencesReadNaturally() {
        let h = habit(["identity": "I am a person who reads every day."])
        #expect(Cheer.line(for: h, streak: 3, missedBefore: false)
            == "3 days in a row. That's one more vote for being a person who reads every day.")
        #expect(Cheer.line(for: habit(["identity": "I'm a runner"]), streak: 7, missedBefore: false)
            == "A whole week in a row. You really are a runner now.")
    }

    @Test func milestones() {
        #expect([7, 30, 100, 365].allSatisfy(Cheer.isMilestone))
        #expect(![1, 6, 8, 29, 31].contains(where: Cheer.isMilestone))
    }

    @Test func aNewHabitIsWelcomedWithItsSmallVersion() {
        let h = habit(["identity": "someone who looks after their teeth", "twoMinute": "Floss just one tooth."])
        #expect(Cheer.welcome(for: h)
            == "That's your first vote for being someone who looks after their teeth. Keep it tiny to start: floss just one tooth.")
        #expect(Cheer.welcome(for: habit())
            == "Your new habit is ready. Tick it off today to start your streak.")
    }
}
