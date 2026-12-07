import 'package:flutter_test/flutter_test.dart';
import 'package:office_management/controllers/app_controller.dart';
import 'package:office_management/core/notifications/notification_routes.dart';
import 'package:office_management/data/api/api_mappers.dart';
import 'package:office_management/models/enums.dart';

void main() {
  test('ticket category picks who handles it (matches backend Ticket::audienceFor)', () {
    expect(AppController.ticketAudienceOf('Manager'), 'manager');
    expect(AppController.ticketAudienceOf('Super Admin'), 'super_admin');
    expect(AppController.ticketAudienceOf('HR'), 'hr');
    expect(AppController.ticketAudienceOf('IT Support'), 'hr');
  });

  test('a ticket notification opens each role\'s helpdesk', () {
    expect(routeForNotification(UserRole.employee, 'ticket'), '/employee/helpdesk');
    expect(routeForNotification(UserRole.manager, 'ticket'), '/manager/helpdesk');
    expect(routeForNotification(UserRole.hr, 'ticket'), '/admin/helpdesk');
  });

  test('API ticket keeps the description and who wrote each reply', () {
    final t = ticketFromJson({
      'id': 7,
      'ticket_number': 'TKT-1',
      'subject': 'Laptop',
      'description': 'Screen is broken',
      'status': 'waiting_for_employee',
      'priority': 'high',
      'category': {'id': 2, 'name': 'Manager'},
      'staff_id': 5,
      'staff_name': 'Rina Sen',
      'created_at': '2026-11-30T10:00:00+05:30',
      'comments': [
        {'id': 1, 'user_id': 9, 'user': 'Mona Roy', 'comment': 'Which model?', 'created_at': '2026-11-30T11:00:00+05:30'},
      ],
    }, currentUserId: '9', myStaffId: '3');

    expect(t.status, 'Waiting on you');
    expect(t.employeeName, 'Rina Sen');
    expect(t.messages.map((m) => m.text), ['Screen is broken', 'Which model?']);
    expect(t.messages.first.fromMe, isFalse);
    expect(t.messages.first.sender, 'Rina Sen');
    expect(t.messages.last.fromMe, isTrue);
    expect(t.messages.last.sender, 'Mona Roy');
  });
}
