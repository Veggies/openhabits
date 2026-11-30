import 'package:core/core.dart';
import 'package:test/test.dart';

// The same lines as CheerTests.swift, so both apps say the same thing.
Habit habit([Map<String, Object?> fields = const {}]) =>
    Habit.fromFields('h', {'name': 'Read', ...fields});

void main() {
  test('a streak is a vote for who you want to be', () {
    expect(
      Cheer.line(
        habit({'identity': 'a reader'}),
        streak: 6,
        missedBefore: false,
      ),
      "6 days in a row. That's one more vote for being a reader.",
    );
  });

  test('without an identity it still says well done', () {
    expect(
      Cheer.line(habit(), streak: 4, missedBefore: false),
      '4 days in a row. Nice work.',
    );
  });

  test('the first day and a week are called out', () {
    final h = habit({'identity': 'a reader'});
    expect(
      Cheer.line(h, streak: 1, missedBefore: false),
      'Day one is done. Every streak starts with this one.',
    );
    expect(
      Cheer.line(h, streak: 7, missedBefore: false),
      'A whole week in a row. You really are a reader now.',
    );
    expect(
      Cheer.line(h, streak: 30, missedBefore: false),
      "30 days in a row. That's who you are now.",
    );
  });

  test('coming back after a miss is praised', () {
    expect(
      Cheer.line(habit(), streak: 9, missedBefore: true),
      "You missed last time, but you didn't miss twice in a row. That's the part that counts.",
    );
    expect(
      Cheer.line(habit({'kind': 'quit'}), streak: 1, missedBefore: true),
      "Yesterday wasn't clear, but today is. That's the part that counts.",
    );
  });

  test('breaking a habit counts clear days', () {
    final h = habit({'kind': 'quit'});
    expect(
      Cheer.line(h, streak: 1, missedBefore: false),
      'Your first clear day. Every streak starts with this one.',
    );
    expect(
      Cheer.line(h, streak: 5, missedBefore: false),
      '5 clear days in a row. Keep going.',
    );
  });

  test('identities written as sentences read naturally', () {
    expect(
      Cheer.line(
        habit({'identity': 'I am a person who reads every day.'}),
        streak: 3,
        missedBefore: false,
      ),
      "3 days in a row. That's one more vote for being a person who reads every day.",
    );
    expect(
      Cheer.line(
        habit({'identity': "I'm a runner"}),
        streak: 7,
        missedBefore: false,
      ),
      'A whole week in a row. You really are a runner now.',
    );
  });

  test('milestones', () {
    expect([7, 30, 100, 365].every(Cheer.isMilestone), isTrue);
    expect([1, 6, 8, 29, 31].any(Cheer.isMilestone), isFalse);
  });

  test('a new habit is welcomed with its small version', () {
    expect(
      Cheer.welcome(
        habit({
          'identity': 'someone who looks after their teeth',
          'twoMinute': 'Floss just one tooth.',
        }),
      ),
      "That's your first vote for being someone who looks after their teeth. Keep it tiny to start: floss just one tooth.",
    );
    expect(
      Cheer.welcome(habit()),
      'Your new habit is ready. Tick it off today to start your streak.',
    );
  });
}
