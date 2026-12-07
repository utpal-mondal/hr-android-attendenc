import '../../models/enums.dart';

/// Screen to open when a push notification is tapped. [type] is the
/// backend's `data.type` (see NotificationEvents.php in the backend); anything unknown
/// opens the role's Notifications page.
String routeForNotification(UserRole role, String? type) {
  final t = type ?? '';
  final base = role.basePath;
  final fallback = '$base/notifications';

  // Check-out reminder (CheckoutReminder): the screen with the punch button.
  if (t == 'checkout_reminder') return role == UserRole.employee ? '/employee/attendance' : role.homePath;

  // Requests waiting for a decision go to the approval queue.
  const toReview = {'leave_request', 'leave_withdrawn', 'wfh_request', 'correction_request'};
  if (toReview.contains(t)) {
    return switch (role) {
      UserRole.manager => '/manager/approvals',
      UserRole.hr => '/admin/approvals',
      UserRole.employee => fallback,
    };
  }

  return switch (role) {
    UserRole.employee => switch (t) {
        _ when t.startsWith('leave_') => '/employee/leave',
        _ when t.startsWith('wfh_') => '/employee/wfh',
        _ when t.startsWith('correction_') => '/employee/attendance/history',
        _ when t.startsWith('expense_') => '/employee/expenses',
        _ when t.startsWith('asset_') => '/employee/assets',
        'holiday' => '/employee/holidays',
        'announcement' => '/employee/announcements',
        'shift' => '/employee/attendance',
        'meeting' => '/employee/meetings',
        'ticket' => '/employee/helpdesk',
        'document' => '/employee/documents',
        _ => fallback,
      },
    UserRole.manager => switch (t) {
        _ when t.startsWith('asset_') => '/manager/assets',
        'shift' || 'correction_approved' || 'correction_rejected' => '/manager/attendance',
        'ticket' => '/manager/helpdesk',
        'holiday' => '/manager/holidays',
        _ => fallback,
      },
    UserRole.hr => switch (t) {
        'expense_submitted' => '/admin/expenses',
        _ when t.startsWith('asset_') => '/admin/assets',
        _ when t.startsWith('leave_') => '/admin/leaves',
        _ when t.startsWith('wfh_') => '/admin/wfh',
        'holiday' => '/admin/holidays',
        'announcement' => '/admin/announcements',
        'shift' => '/admin/shifts',
        'document' => '/admin/documents',
        'ticket' => '/admin/helpdesk',
        _ => fallback,
      },
  };
}
