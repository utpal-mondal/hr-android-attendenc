import 'package:flutter_test/flutter_test.dart';
import 'package:office_management/controllers/app_controller.dart';
import 'package:office_management/models/models.dart';
import 'package:office_management/repositories/mock_app_repository.dart';

/// Yearly allowances set by HR, and HR adding / cancelling leave and WFH
/// for an employee (mock backend).
void main() {
  Future<AppController> start(UserRole role) async {
    final app = AppController(MockAppRepository());
    await app.start(role);
    return app;
  }

  /// A free weekday (not Wednesday) later this year for [emp], or null.
  DateTime? freeDay(AppController app, String emp) {
    final now = DateTime.now();
    for (var d = DateTime(now.year, now.month, now.day + 1); d.year == now.year; d = DateTime(d.year, d.month, d.day + 1)) {
      if (d.weekday >= DateTime.saturday || d.weekday == AppController.wfhWeekday) continue;
      final busy = app.leaves.any((l) => l.employeeId == emp && !d.isBefore(l.from) && !d.isAfter(l.to)) ||
          app.wfhRequests.any((w) => w.employeeId == emp && !d.isBefore(w.from) && !d.isAfter(w.to));
      if (!busy) return d;
    }
    return null;
  }

  test('only HR may manage leave for others', () async {
    expect((await start(UserRole.hr)).canManageLeave, isTrue);
    expect((await start(UserRole.manager)).canManageLeave, isFalse);
    expect((await start(UserRole.employee)).canManageLeave, isFalse);
  });

  test('remaining never goes below zero and a used-up allowance is exhausted', () {
    final b = LeaveBalance(type: 'Casual Leave', total: 2, used: 3, pending: 0);
    expect(b.remaining, 0);
    expect(b.exhausted, isTrue);
    expect(LeaveBalance(type: 'Loss of Pay', total: 0, used: 5, pending: 0, limited: false).exhausted, isFalse);
  });

  test('WFH days skip weekends and the company WFH weekday', () {
    // Mon 7 Dec 2026 .. Sun 13 Dec 2026: Mon, Tue, Thu, Fri count.
    expect(AppController.wfhCountedDays(DateTime(2026, 12, 7), DateTime(2026, 12, 13)), 4);
    // A holiday on Friday: Mon, Tue, Thu.
    expect(AppController.wfhCountedDays(DateTime(2026, 12, 7), DateTime(2026, 12, 13), holidays: {DateTime(2026, 12, 11)}), 3);
  });

  test('an employee with nothing left only gets a message', () async {
    final app = await start(UserRole.employee);
    final me = app.me.id;
    expect(await app.saveAllowances(me, leave: {for (final t in app.leaveTypes) t: 0}, wfhDays: 0), isTrue);

    expect(app.balancesFor(me).every((b) => b.remaining == 0), isTrue);
    expect(app.wfhBalanceFor(me)!.remaining, 0);
    expect(app.leaveBlockedReason, contains('has not been set yet'));
    expect(app.wfhBlockedReason, contains('has not been set yet'));

    final day = freeDay(app, me);
    if (day == null) return; // last days of the year
    final type = app.leaveTypes.first;
    expect(await app.submitLeave(type: type, from: day, to: day, halfDay: false, reason: 'Family function', attachment: false), isFalse);
    expect(await app.submitWfh(from: day, to: day, reason: 'Plumber visit at home'), isFalse);

    // HR gives one more day than already taken: one request fits, the
    // next is refused.
    final wfhTaken = app.wfhBalanceFor(me)!.used + app.wfhBalanceFor(me)!.pending;
    final leaveTaken = app.balancesFor(me).firstWhere((b) => b.type == type);
    expect(await app.saveAllowances(me, leave: {type: leaveTaken.used + leaveTaken.pending + 1}, wfhDays: wfhTaken + 1), isTrue);
    expect(app.leaveBlockedReason, isNull);
    expect(app.wfhBlockedReason, isNull);
    expect(await app.submitWfh(from: day, to: day, reason: 'Plumber visit at home'), isTrue);
    expect(app.wfhBalanceFor(me)!.remaining, 0);
    expect(app.wfhBlockedReason, contains('used all your work from home days'));
  });

  test('added leave is approved, uses the balance, refuses overlaps and can be cancelled', () async {
    final app = await start(UserRole.hr);
    final emp = app.employees.firstWhere((e) => e.id != app.me.id).id;
    final day = freeDay(app, emp);
    if (day == null) return; // last days of the year
    double used() => app.balancesFor(emp).firstWhere((b) => b.type == 'Casual Leave').used;
    final before = used();

    expect(await app.addLeaveFor(emp, type: 'Casual Leave', from: day, to: day), isTrue);
    final l = app.leavesFor(emp).firstWhere((r) => r.from == day);
    expect(l.status, RequestStatus.approved);
    expect(used(), before + 1);

    expect(await app.addLeaveFor(emp, type: 'Sick Leave', from: day, to: day), isFalse);

    expect(await app.cancelLeaveFor(l), isTrue);
    expect(l.status, RequestStatus.rejected);
    expect(used(), before);
  });

  test('HR cannot add more WFH than the allowance', () async {
    final app = await start(UserRole.hr);
    final emp = app.employees.firstWhere((e) => e.id != app.me.id).id;
    final day = freeDay(app, emp);
    if (day == null) return;
    expect(await app.saveAllowances(emp, leave: const {}, wfhDays: 0), isTrue);
    expect(await app.addWfhFor(emp, from: day, to: day), isFalse);
    expect(await app.saveAllowances(emp, leave: const {}, wfhDays: 5), isTrue);
    expect(await app.addWfhFor(emp, from: day, to: day), isTrue);
    expect(app.isWfhDay(emp, day), isTrue);

    final w = app.wfhFor(emp).firstWhere((r) => r.from == day);
    expect(await app.cancelWfhFor(w), isTrue);
    expect(app.wfhFor(emp).firstWhere((r) => r.from == day).status, RequestStatus.rejected);
  });

  test('WFH cannot start in the past', () async {
    final app = await start(UserRole.hr);
    final emp = app.employees.firstWhere((e) => e.id != app.me.id).id;
    final now = DateTime.now();
    final past = DateTime(now.year, now.month, now.day - 1);
    expect(await app.addWfhFor(emp, from: past, to: past), isFalse);
  });
}
