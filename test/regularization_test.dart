import 'package:flutter_test/flutter_test.dart';
import 'package:office_management/controllers/app_controller.dart';
import 'package:office_management/core/utils/formatters.dart';
import 'package:office_management/models/models.dart';
import 'package:office_management/repositories/mock_app_repository.dart';

/// Regularization: approving re-evaluates the day against the shift like a
/// punch, and a past day without a check-out does not keep counting hours.
void main() {
  // A Monday (not the WFH weekday) well in the past.
  final day = DateTime(2030, 1, 7);

  Future<AppController> start() async {
    final app = AppController(MockAppRepository());
    await app.start(UserRole.employee);
    return app;
  }

  test('punch status follows the shift start + grace and the WFH weekday', () async {
    final app = await start();
    final me = app.me.id;
    final w = app.shiftWindow(me, day);
    final grace = Duration(minutes: app.shiftFor(me).graceMinutes);

    expect(app.punchStatus(me, day, w.start), AttendanceStatus.present);
    expect(app.punchStatus(me, day, w.start.add(grace)), AttendanceStatus.present);
    expect(app.punchStatus(me, day, w.start.add(grace + const Duration(minutes: 1))), AttendanceStatus.late);

    final wednesday = DateTime(2030, 1, 9);
    expect(app.punchStatus(me, wednesday, DateTime(2030, 1, 9, 13)), AttendanceStatus.wfh);
  });

  test('approving a late correction marks the day late with the requested times', () async {
    final app = await start();
    final me = app.me.id;
    final w = app.shiftWindow(me, day);
    final checkIn = w.start.add(const Duration(hours: 1));

    expect(await app.submitRegularization(date: day, checkIn: checkIn, checkOut: w.end, reason: 'Forgot to punch in', attachment: false), isTrue);
    // A second pending request for the same day is refused.
    expect(await app.submitRegularization(date: day, checkIn: w.start, checkOut: w.end, reason: 'Forgot to punch in', attachment: false), isFalse);

    // Approve as a reviewer would.
    final item = app.approvals(kinds: {ApprovalKind.regularization}).firstWhere((a) => a.employeeId == me && a.status == RequestStatus.pending && a.detail.contains('7 Jan 2030'));
    expect(await app.reviewApproval(item, RequestStatus.approved), isTrue);

    final rec = app.recordOn(me, day)!;
    expect(rec.status, AttendanceStatus.late);
    expect(rec.checkIn, checkIn);
    expect(rec.checkOut, w.end);
    expect(rec.worked, w.end.difference(checkIn));
  });

  Future<void> approveMine(AppController app, DateTime d) async {
    final item = app
        .approvals(kinds: {ApprovalKind.regularization})
        .firstWhere((a) => a.employeeId == app.me.id && a.status == RequestStatus.pending && a.detail.contains(Fmt.date(d)));
    expect(await app.reviewApproval(item, RequestStatus.approved), isTrue);
  }

  test('correcting only the check-out keeps the recorded check-in', () async {
    final app = await start();
    final me = app.me.id;
    final d = DateTime(2030, 1, 8);
    final w = app.shiftWindow(me, d);
    final checkIn = w.start.add(const Duration(minutes: 40));
    app.attendance.add(Attendance(id: 'A-x1', employeeId: me, date: d, status: AttendanceStatus.late, checkIn: checkIn));

    expect(await app.submitRegularization(date: d, checkOut: w.end, reason: 'Forgot to punch out', attachment: false), isTrue);
    final req = app.regularizationsFor(me).first;
    expect(req.requestedIn, isNull);
    expect(req.describe(Fmt.time), startsWith('Check-out'));

    await approveMine(app, d);
    final rec = app.recordOn(me, d)!;
    expect(rec.checkIn, checkIn);
    expect(rec.checkOut, w.end);
    expect(rec.status, AttendanceStatus.late);
  });

  test('correcting only the check-in keeps the recorded check-out', () async {
    final app = await start();
    final me = app.me.id;
    final d = DateTime(2030, 1, 10);
    final w = app.shiftWindow(me, d);
    final out = w.end.add(const Duration(minutes: 15));
    app.attendance.add(Attendance(id: 'A-x2', employeeId: me, date: d, status: AttendanceStatus.late, checkIn: w.start.add(const Duration(hours: 2)), checkOut: out));

    expect(await app.submitRegularization(date: d, checkIn: w.start, reason: 'Punched in late by mistake', attachment: false), isTrue);
    await approveMine(app, d);
    final rec = app.recordOn(me, d)!;
    expect(rec.checkIn, w.start);
    expect(rec.checkOut, out);
    expect(rec.status, AttendanceStatus.present);
  });

  test('a check-out alone needs a recorded check-in', () async {
    final app = await start();
    final d = DateTime(2030, 1, 11);
    final w = app.shiftWindow(app.me.id, d);
    expect(await app.submitRegularization(date: d, checkOut: w.end, reason: 'Forgot to punch out', attachment: false), isFalse);
  });

  test('a past day without a check-out is a missed check-out, not hours worked', () {
    final past = Attendance(id: 'A2', employeeId: 'E1', date: DateTime(2020, 1, 6), status: AttendanceStatus.present, checkIn: DateTime(2020, 1, 6, 9, 30));
    expect(past.missedCheckOut, isTrue);
    expect(past.isOpenSession, isFalse);
    expect(past.worked, Duration.zero);

    final now = DateTime.now();
    final open = Attendance(id: 'A3', employeeId: 'E1', date: now, status: AttendanceStatus.present, checkIn: now.subtract(const Duration(hours: 2)));
    expect(open.isOpenSession, isTrue);
    expect(open.worked.inMinutes, greaterThanOrEqualTo(119));
  });
}
