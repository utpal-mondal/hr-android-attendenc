import 'package:flutter_test/flutter_test.dart';
import 'package:office_management/controllers/app_controller.dart';
import 'package:office_management/models/models.dart';
import 'package:office_management/repositories/mock_app_repository.dart';

/// An employee's shift must be their assigned one; someone without one gets
/// the shift most colleagues are on, never an arbitrary first row or 9-6.
void main() {
  Employee emp(String id, String shift) => Employee(
        id: id,
        name: id,
        email: '',
        phone: '',
        department: '',
        designation: '',
        branch: '',
        shift: shift,
        joinDate: DateTime(2024),
      );

  test('assigned shift wins; unassigned falls back to the usual shift', () async {
    final app = AppController(MockAppRepository());
    await app.start(UserRole.manager);

    final early = Shift(id: 'S-early', name: 'Early', startHour: 9, startMinute: 0, endHour: 18, endMinute: 0);
    final day = Shift(id: 'S-day', name: 'Day', startHour: 10, startMinute: 30, endHour: 19, endMinute: 30);
    final onEarly = emp('E1', 'Early');
    final unassigned = emp('E2', '');
    final unknown = emp('E3', 'Deleted shift');
    app.shifts = [early, day]; // "Early" listed first on purpose
    app.employees = [onEarly, unassigned, unknown, emp('E4', 'Day'), emp('E5', 'Day')];
    app.notifyListeners();

    expect(app.shiftOf(onEarly), same(early));
    expect(app.shiftOf(unassigned), same(day));
    expect(app.shiftOf(unknown), same(day));
  });
}
