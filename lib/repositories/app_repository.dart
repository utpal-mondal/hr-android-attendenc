import 'dart:typed_data';

import '../models/models.dart';

/// Everything the app needs, loaded in one go.
class AppSnapshot {
  AppSnapshot({
    required this.employees,
    required this.departments,
    required this.branches,
    required this.shifts,
    required this.holidays,
    required this.attendance,
    required this.leaves,
    required this.wfhRequests,
    required this.regularizations,
    required this.announcements,
    required this.notifications,
    required this.documents,
    required this.payslips,
    required this.expenses,
    required this.meetings,
    required this.assets,
    required this.tickets,
    required this.auditLogs,
    this.leaveTypeNames = const [],
    this.leaveBalances = const [],
    this.wfhBalance,
  });

  final List<Employee> employees;
  final List<Department> departments;
  final List<Branch> branches;
  final List<Shift> shifts;
  final List<Holiday> holidays;
  final List<Attendance> attendance;
  final List<LeaveRequest> leaves;
  final List<WFHRequest> wfhRequests;
  final List<RegularizationRequest> regularizations;
  final List<Announcement> announcements;
  final List<AppNotification> notifications;
  final List<DocumentItem> documents;
  final List<Payslip> payslips;
  final List<Expense> expenses;
  final List<Meeting> meetings;
  final List<Asset> assets;
  final List<Ticket> tickets;
  final List<AuditLog> auditLogs;

  /// Leave types offered by the backend (`/leave/types`), by display name.
  /// Empty in mock mode — the controller falls back to its demo quota.
  final List<String> leaveTypeNames;

  /// Server-computed leave balances for the signed-in employee
  /// (`/leave/balances`). Empty in mock mode.
  final List<LeaveBalance> leaveBalances;

  /// The signed-in employee's yearly WFH allowance (`/wfh/balance`). Null in
  /// mock mode.
  final LeaveBalance? wfhBalance;
}

/// One employee's yearly leave balances (one per leave type) and WFH.
typedef Allowances = ({List<LeaveBalance> leave, LeaveBalance wfh});

/// Thrown by a repository write hook when the backend rejected or never
/// received the change. [message] is safe to show to the user.
class RepoWriteException implements Exception {
  RepoWriteException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Repository contract.
///
/// The UI never talks to mock lists directly. Controllers depend on this
/// interface, so the [MockAppRepository] can later be swapped for an
/// `ApiAppRepository` (Dio + REST) without touching any screen.
abstract class AppRepository {
  /// Employee id for the signed-in user (mock: per-role demo id; API: staff id).
  String userIdFor(UserRole role);

  /// Extra option lists used by dropdowns. Mock returns demo values; the API
  /// repository caches `/leave/types`, `/expense/categories` and
  /// `/ticket-categories` from the last [load].
  List<String> get leaveTypeNames;
  List<String> get expenseCategoryNames;
  List<String> get ticketCategoryNames;

  /// Server error message from the most recent failed write call, if any.
  /// Null in the mock repository and after any successful write.
  String? get lastError;

  Future<AppSnapshot> load();

  /// Reloads only the leave / WFH / attendance-correction requests, so the
  /// approval queues pick up new requests without a full reload. Returns
  /// null when nothing should change (demo data, or the request failed).
  Future<({List<LeaveRequest> leaves, List<WFHRequest> wfh, List<RegularizationRequest> regularizations})?> loadRequests();

  /// Reloads this year's and next year's holidays (so ones added on the admin
  /// website show when a holiday screen opens). Null = keep the current list.
  Future<List<Holiday>?> loadHolidays();

  /// Drops any cached server responses so the next [load] reads fresh data
  /// (e.g. shift times an admin just changed on the web panel).
  void clearCache();

  /// Refetches only the organisation lookups (departments, branches, shifts)
  /// used by the Add Employee form. Unlike [load], errors are thrown so the
  /// form can show them instead of silently rendering empty dropdowns.
  Future<({List<Department> departments, List<Branch> branches, List<Shift> shifts})> loadOrgLookups();

  /// One employee's attendance for [from]..[to] (inclusive dates), for
  /// periods older than what [load] fetches (e.g. "this year" on a profile).
  /// Mock: returns an empty list (all demo data is already loaded). Throws
  /// on failure.
  Future<List<Attendance>> loadAttendanceFor(String employeeId, DateTime from, DateTime to);

  // Write-side hooks. The mock implementation is a no-op because the
  // controller keeps local state; the API implementation POSTs/PUTs here and
  // throws [RepoWriteException] when the write fails.
  // `isNew` distinguishes create calls from updates on local-only items.
  Future<void> saveEmployee(Employee employee, {bool isNew});
  Future<void> saveAttendance(Attendance attendance);
  Future<void> saveLeave(LeaveRequest request);
  Future<void> saveWfh(WFHRequest request);
  Future<void> saveRegularization(RegularizationRequest request);

  /// Suggested yearly allowance per leave type name: the leave type's
  /// "Max days / year" (admin website). Only used to prefill HR's allowance
  /// form and for "give everyone the default"; not an employee's allowance.
  Map<String, double> get leaveQuotas;

  /// This year's leave and WFH balances for one employee (HR / Super Admin,
  /// or the signed-in user). Null when they can't be fetched (mock: always
  /// null, the controller works them out locally).
  Future<Allowances?> loadBalancesFor(String employeeId);

  /// HR sets an employee's yearly allowance: days per leave type name and
  /// WFH days. Returns the new balances (mock: null). Throws
  /// [RepoWriteException] on failure.
  Future<Allowances?> saveAllowances(String employeeId, {required Map<String, double> leave, required double wfhDays});

  /// Gives every active employee without an allowance this year the
  /// default (each leave type's "Max days / year", plus [wfhDays] WFH days).
  /// Returns the server's message. Throws [RepoWriteException] on failure.
  Future<String> applyDefaultAllowances({double? wfhDays});

  /// Leave / WFH added by HR for an employee: stored as already approved.
  /// Returns the stored request. Throws [RepoWriteException] on failure.
  Future<LeaveRequest> addLeaveFor(String employeeId,
      {required String type, required DateTime from, required DateTime to, bool halfDay = false, String reason = ''});
  Future<WFHRequest> addWfhFor(String employeeId, {required DateTime from, required DateTime to, String reason = ''});

  /// Cancels approved leave (the days go back to the balance).
  Future<void> cancelLeaveFor(LeaveRequest request);

  /// Cancels approved WFH that hasn't ended and returns it as stored: still
  /// approved but ending yesterday when it had already started, otherwise
  /// cancelled (status rejected in the app's enum).
  Future<WFHRequest> cancelWfhFor(WFHRequest request);

  // Organisation setup (HR/SA only).
  Future<void> saveDepartment(Department department, {bool isNew});
  Future<void> saveBranch(Branch branch, {bool isNew});
  Future<void> saveShift(Shift shift, {bool isNew});
  Future<void> saveHoliday(Holiday holiday);
  Future<void> deleteHoliday(Holiday holiday);

  // Announcements & notifications.
  Future<void> saveAnnouncement(Announcement announcement, {bool isNew});
  Future<void> publishAnnouncement(Announcement announcement);
  Future<void> markNotificationRead(AppNotification notification);
  Future<void> markAllNotificationsRead();

  // Documents, expenses, assets, helpdesk.
  Future<void> deleteDocument(DocumentItem document);

  /// Uploads a company document (visible to all staff) and returns it as
  /// stored by the server. Mock: returns a local item.
  Future<DocumentItem> uploadDocument({required String title, required String category, required String filename, required List<int> bytes});

  /// Downloads a document to [savePath]. Mock: throws (nothing to download).
  Future<void> downloadDocument(DocumentItem document, String savePath);
  Future<void> saveExpense(Expense expense, {bool isNew});
  Future<void> saveAsset(Asset asset, {bool isNew});
  Future<void> assignAsset(Asset asset, String? employeeId);

  /// The asset's photo from the server, or null when it has none. Mock: null.
  Future<Uint8List?> loadAssetImage(Asset asset);
  Future<void> saveTicket(Ticket ticket, {bool isNew});
  Future<void> replyTicket(Ticket ticket, String text);

  /// [status] is the display label (In Progress, Waiting on you, Resolved, Closed).
  Future<void> setTicketStatus(Ticket ticket, String status);

  // Organisation-wide settings (`/admin/settings`, Super Admin only).
  Future<Map<String, String>> loadCompanySettings();
  Future<void> saveCompanySettings(Map<String, Object?> settings);
}
