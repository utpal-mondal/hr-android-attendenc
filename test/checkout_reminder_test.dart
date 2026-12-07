import 'package:flutter_test/flutter_test.dart';
import 'package:office_management/controllers/app_controller.dart';
import 'package:office_management/core/notifications/notification_routes.dart';
import 'package:office_management/data/notify/checkout_reminder.dart';
import 'package:office_management/models/models.dart';
import 'package:office_management/repositories/mock_app_repository.dart';

/// The check-out reminder is set for the shift end while checked in, and
/// cleared once checked out.
void main() {
  test('reminder time follows today\'s punch state', () async {
    final app = AppController(MockAppRepository());
    await app.start(UserRole.employee);
    final me = app.me.id;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    app.attendance.removeWhere((a) => a.employeeId == me && app.recordOn(me, now) == a);

    expect(app.checkOutReminderAt, isNull, reason: 'not checked in yet');

    final rec = Attendance(id: 'A-rem', employeeId: me, date: today, status: AttendanceStatus.present, checkIn: now);
    app.attendance.add(rec);
    expect(app.checkOutReminderAt, app.shiftWindow(me, today).end);

    rec.checkOut = now.add(const Duration(minutes: 1));
    expect(app.checkOutReminderAt, isNull, reason: 'already checked out');
  });

  test('default: 10 min before shift end, then 20, 30, 10 ... min apart for 2 h', () {
    final end = DateTime(2030, 1, 7, 18);
    final slots = checkOutReminderSlots(end, custom: false, minutes: 20);
    expect(slots.map((s) => s.at), [
      for (final (h, m) in [(17, 50), (18, 10), (18, 40), (18, 50), (19, 10), (19, 40), (19, 50)]) DateTime(2030, 1, 7, h, m),
    ]);
    expect(slots.length, lessThanOrEqualTo(checkOutReminderMaxSlots));
  });

  test('custom: the chosen minutes before shift end, then every that many minutes for 2 h', () {
    final end = DateTime(2030, 1, 7, 18);
    for (final m in checkOutReminderChoices) {
      final slots = checkOutReminderSlots(end, custom: true, minutes: m);
      expect(slots.map((s) => s.at), [
        end.subtract(Duration(minutes: m)),
        for (var a = m; a <= 120; a += m) end.add(Duration(minutes: a)),
      ]);
      expect(slots.first.title, contains('$m min'));
      expect(slots.length, lessThanOrEqualTo(checkOutReminderMaxSlots));
    }
    expect(checkOutReminderSlots(end, custom: true, minutes: 20).map((s) => s.at.minute).toList(), [40, 20, 40, 0, 20, 40, 0]);
  });

  test('tapping the reminder opens the punch screen', () {
    expect(routeForNotification(UserRole.employee, 'checkout_reminder'), '/employee/attendance');
    expect(routeForNotification(UserRole.manager, 'checkout_reminder'), '/manager/home');
  });
}
