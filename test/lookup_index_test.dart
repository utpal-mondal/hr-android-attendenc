import 'package:flutter_test/flutter_test.dart';
import 'package:office_management/controllers/app_controller.dart';
import 'package:office_management/models/models.dart';
import 'package:office_management/repositories/mock_app_repository.dart';

/// The O(1) lookup indexes in AppController must agree with the data and
/// follow list changes (new list, added / removed rows, notifyListeners).
void main() {
  test('attendance and employee lookups follow list changes', () async {
    final app = AppController(MockAppRepository());
    await app.start(UserRole.manager);

    for (final a in app.attendance.take(50)) {
      expect(app.recordOn(a.employeeId, a.date)?.employeeId, a.employeeId);
    }
    final e = app.employees.first;
    expect(app.employeeById(e.id), same(e));

    final day = DateTime(2030, 1, 2);
    expect(app.statusOn(e.id, day), AttendanceStatus.absent);
    final rec = Attendance(id: 'X1', employeeId: e.id, date: day, status: AttendanceStatus.late);
    app.attendance.add(rec); // no notify: the length change must be noticed
    expect(app.recordOn(e.id, DateTime(2030, 1, 2, 15, 30)), same(rec));
    app.attendance.remove(rec);
    expect(app.recordOn(e.id, day), isNull);

    app.attendance = [rec]; // replaced list
    expect(app.statusOn(e.id, day), AttendanceStatus.late);
  });

  test('cached approvals match the requests and refresh on change', () async {
    final app = AppController(MockAppRepository());
    await app.start(UserRole.hr);

    int pendingByHand() =>
        app.leaves.where((l) => l.status == RequestStatus.pending).length +
        app.wfhRequests.where((w) => w.status == RequestStatus.pending).length +
        app.regularizations.where((r) => r.status == RequestStatus.pending).length;

    expect(app.pendingCount(), pendingByHand());
    final pending = app.approvals().firstWhere((a) => a.status == RequestStatus.pending);
    expect(await app.reviewApproval(pending, RequestStatus.approved), isTrue);
    expect(app.pendingCount(), pendingByHand());
    expect(app.approvals().firstWhere((a) => a.id == pending.id && a.kind == pending.kind).status, RequestStatus.approved);
  });
}
