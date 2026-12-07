import 'package:flutter_test/flutter_test.dart';
import 'package:office_management/controllers/app_controller.dart';
import 'package:office_management/core/utils/formatters.dart';
import 'package:office_management/models/models.dart';
import 'package:office_management/repositories/mock_app_repository.dart';

/// Holidays HR adds: not taken from leave / WFH, shown as "Holiday" in
/// attendance instead of absent.
void main() {
  Future<AppController> start(UserRole role) async {
    final app = AppController(MockAppRepository());
    await app.start(role);
    return app;
  }

  test('a holiday with no punch is a holiday, not an absence', () async {
    final app = await start(UserRole.hr);
    final emp = app.employees.first.id;
    // A future weekday with no record yet.
    final day = DateTime(DateTime.now().year + 1, 3, 3);
    expect(app.statusOn(emp, day), AttendanceStatus.absent);
    app.addHoliday('Founders day', day, 'Public');
    expect(app.isHoliday(day), isTrue);
    expect(app.statusOn(emp, day), AttendanceStatus.holiday);
    expect(app.upcomingHolidays.any((h) => sameDay(h.date, day)), isTrue);
  });

  test('leave days skip weekends and holidays', () async {
    final app = await start(UserRole.hr);
    // Mon 1 .. Sun 7 Mar 2027 with a holiday on Wed 3rd: Mon, Tue, Thu, Fri.
    app.addHoliday('Founders day', DateTime(2027, 3, 3), 'Public');
    expect(app.leaveDaysBetween(DateTime(2027, 3, 1), DateTime(2027, 3, 7)), 4);
    expect(app.leaveDaysBetween(DateTime(2027, 3, 3), DateTime(2027, 3, 3)), 0);
    expect(app.leaveDaysBetween(DateTime(2027, 3, 3), DateTime(2027, 3, 3), halfDay: true), 0);
    expect(app.leaveDaysBetween(DateTime(2027, 3, 4), DateTime(2027, 3, 4), halfDay: true), 0.5);
  });
}
