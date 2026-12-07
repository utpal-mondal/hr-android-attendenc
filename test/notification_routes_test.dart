import 'package:flutter_test/flutter_test.dart';
import 'package:office_management/core/notifications/notification_routes.dart';
import 'package:office_management/models/enums.dart';

void main() {
  group('push notification tap opens', () {
    test('the approval queue for new requests', () {
      expect(routeForNotification(UserRole.manager, 'leave_request'), '/manager/approvals');
      expect(routeForNotification(UserRole.hr, 'wfh_request'), '/admin/approvals');
      expect(routeForNotification(UserRole.hr, 'correction_request'), '/admin/approvals');
    });

    test("the employee's own screens for decisions and changes", () {
      expect(routeForNotification(UserRole.employee, 'leave_approved'), '/employee/leave');
      expect(routeForNotification(UserRole.employee, 'wfh_rejected'), '/employee/wfh');
      expect(routeForNotification(UserRole.employee, 'holiday'), '/employee/holidays');
      expect(routeForNotification(UserRole.employee, 'announcement'), '/employee/announcements');
      expect(routeForNotification(UserRole.employee, 'shift'), '/employee/attendance');
      expect(routeForNotification(UserRole.employee, 'asset_assigned'), '/employee/assets');
    });

    test('admin pages for HR', () {
      expect(routeForNotification(UserRole.hr, 'holiday'), '/admin/holidays');
      expect(routeForNotification(UserRole.hr, 'expense_submitted'), '/admin/expenses');
    });

    test('the notifications list when there is no better screen', () {
      expect(routeForNotification(UserRole.manager, 'meeting'), '/manager/notifications');
      expect(routeForNotification(UserRole.manager, 'holiday'), '/manager/holidays');
      expect(routeForNotification(UserRole.employee, null), '/employee/notifications');
      expect(routeForNotification(UserRole.hr, 'something_new'), '/admin/notifications');
    });
  });
}
