import 'package:flutter_test/flutter_test.dart';
import 'package:office_management/core/widgets/request_duration_field.dart';
import 'package:office_management/models/models.dart';

void main() {
  // 2026-11-26 is a Thursday.
  final thu = DateTime(2026, 11, 26);
  final fri = DateTime(2026, 11, 27);
  final sat = DateTime(2026, 11, 28);
  final sun = DateTime(2026, 11, 29);
  final tue = DateTime(2026, 12, 1);

  test('single and half day count one date only', () {
    expect(RequestDates(RequestSpan.single, thu, thu).workingDays, 1);
    expect(RequestDates(RequestSpan.half, thu, thu).workingDays, 0.5);
    expect(RequestDates(RequestSpan.single, sat, sat).workingDays, 0);
    expect(RequestDates(RequestSpan.half, sat, sat).workingDays, 0);
  });

  test('multiple days skip weekends and need an end date', () {
    expect(RequestDates(RequestSpan.multiple, thu, null).workingDays, 0);
    expect(RequestDates(RequestSpan.multiple, thu, tue).workingDays, 4); // Thu, Fri, Mon, Tue
    expect(RequestDates(RequestSpan.multiple, sat, sun).workingDays, 0);
  });

  test('holidays are skipped like weekends', () {
    final holidays = {fri};
    expect(RequestDates(RequestSpan.multiple, thu, tue).workingDaysExcept(holidays), 3); // Thu, Mon, Tue
    expect(RequestDates(RequestSpan.multiple, thu, tue).holidaysIn(holidays), 1);
    expect(RequestDates(RequestSpan.single, fri, fri).workingDaysExcept(holidays), 0);
    expect(RequestDates(RequestSpan.half, fri, fri).workingDaysExcept(holidays), 0);
  });

  test('a leave request uses the server count when it has one', () {
    LeaveRequest leave(DateTime from, DateTime to, {bool half = false, double? total}) =>
        LeaveRequest(id: '1', employeeId: '1', type: 'Casual Leave', from: from, to: to, halfDay: half, reason: '', appliedOn: from, totalDays: total);
    expect(leave(thu, tue).days, 4); // Thu, Fri, Mon, Tue
    expect(leave(sat, sat).days, 0);
    expect(leave(thu, thu, half: true).days, 0.5);
    expect(leave(thu, tue, total: 3).days, 3); // the server left out a holiday
  });
}
