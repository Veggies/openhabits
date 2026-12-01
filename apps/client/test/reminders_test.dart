import 'package:client/data/local_store.dart';
import 'package:client/data/reminders.dart';
import 'package:client/data/repo.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' show TZDateTime;

/// Stands in for Windows' notifications. Like the real plugin, it can't
/// cancel "all pending" notifications in one go, but can list the
/// scheduled ones and cancel them one at a time.
class _FakeWindows extends FlutterLocalNotificationsWindows {
  /// Scheduled reminders, by ID, with their titles.
  final scheduled = <int, String?>{};

  /// Reminders already showing in Windows' notification centre.
  final showing = <int>{};

  @override
  Future<bool> initialize({
    required WindowsInitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
  }) async => true;

  @override
  Future<NotificationAppLaunchDetails?>
  getNotificationAppLaunchDetails() async => null;

  @override
  Future<void> zonedSchedule({
    required int id,
    String? title,
    String? body,
    required TZDateTime scheduledDate,
    String? payload,
    DateTimeComponents? matchDateTimeComponents,
    WindowsNotificationDetails? notificationDetails,
  }) async => scheduled[id] = title;

  @override
  Future<List<PendingNotificationRequest>>
  pendingNotificationRequests() async => [
    for (final MapEntry(:key, :value) in scheduled.entries)
      PendingNotificationRequest(key, value, null, null),
  ];

  @override
  Future<void> cancel({required int id, String? tag}) async =>
      scheduled.remove(id);

  @override
  Future<void> cancelAll() async {
    scheduled.clear();
    showing.clear();
  }
}

void main() {
  late _FakeWindows windows;
  late Repo repo;
  late Reminders reminders;

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    windows = _FakeWindows();
    FlutterLocalNotificationsPlatform.instance = windows;
    repo = Repo(LocalStore.inMemory());
    reminders = Reminders(repo);
    await reminders.start();
  });

  tearDown(() {
    reminders.dispose();
    debugDefaultTargetPlatformOverride = null;
  });

  test('reminders at a habit\'s time are scheduled on Windows', () async {
    repo.createHabit({
      'name': 'Read',
      'weekdays': [1, 2, 3, 4, 5, 6, 7],
      'time': '09:00',
    });
    await reminders.setHabitTimes(true);
    await reminders.refresh();
    expect(windows.scheduled, isNotEmpty);
    expect(windows.scheduled.values.toSet(), {'Read'});
  });

  test('working them out again replaces the old ones', () async {
    final read = repo.createHabit({
      'name': 'Read',
      'weekdays': [1, 2, 3, 4, 5, 6, 7],
      'time': '09:00',
    });
    await reminders.setHabitTimes(true);
    await reminders.refresh();
    final before = windows.scheduled.length;
    await reminders.refresh();
    expect(windows.scheduled.length, before);

    // Without a time, the habit has nothing to remind you of.
    repo.updateHabit(read, {'time': null});
    await reminders.refresh();
    expect(windows.scheduled, isEmpty);
  });

  test("a reminder that's already showing stays put", () async {
    windows.showing.add(42);
    await reminders.setCheckIn(true);
    await reminders.refresh();
    expect(windows.showing, {42});
  });
}
