import 'dart:typed_data';

import '../mock_data/mock_data.dart';
import '../models/models.dart';
import 'app_repository.dart';

/// First-demo implementation backed by generated static data.
class MockAppRepository implements AppRepository {
  @override
  String userIdFor(UserRole role) => switch (role) {
        UserRole.employee => MockData.employeeId,
        UserRole.manager => MockData.managerId,
        UserRole.hr => MockData.hrId,
      };

  @override
  List<String> get leaveTypeNames => const ['Casual Leave', 'Sick Leave', 'Earned Leave', 'Comp Off'];

  @override
  List<String> get expenseCategoryNames =>
      const ['Travel', 'Meals', 'Equipment', 'Training', 'Software', 'Office'];

  @override
  List<String> get ticketCategoryNames => const ['HR', 'Manager', 'Super Admin'];

  @override
  String? get lastError => null;

  @override
  void clearCache() {}

  @override
  Future<AppSnapshot> load() async {
    // Short simulated latency (was 1.1 s on every load, which made demo
    // mode feel slow); just enough for the shimmer not to flash.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    return MockData.build();
  }

  @override
  Future<({List<LeaveRequest> leaves, List<WFHRequest> wfh, List<RegularizationRequest> regularizations})?> loadRequests() async =>
      null; // demo data only changes locally

  @override
  Future<List<Holiday>?> loadHolidays() async => null;

  @override
  Future<({List<Department> departments, List<Branch> branches, List<Shift> shifts})> loadOrgLookups() async {
    final s = MockData.build();
    return (departments: s.departments, branches: s.branches, shifts: s.shifts);
  }

  @override
  Future<Uint8List?> loadAssetImage(Asset asset) async => null;

  @override
  Future<List<Attendance>> loadAttendanceFor(String employeeId, DateTime from, DateTime to) async => const [];

  @override
  Future<void> saveEmployee(Employee employee, {bool isNew = false}) async {}

  @override
  Future<void> saveAttendance(Attendance attendance) async {}

  @override
  Future<void> saveLeave(LeaveRequest request) async {}

  @override
  Future<void> saveWfh(WFHRequest request) async {}

  @override
  Future<void> saveRegularization(RegularizationRequest request) async {}

  /// Demo-build default yearly leave allowance (mock mode only).
  static const Map<String, double> demoLeaveQuota = {
    'Casual Leave': 12,
    'Sick Leave': 10,
    'Earned Leave': 18,
    'Comp Off': 4,
  };

  /// Demo-build default yearly WFH allowance (mock mode only).
  static const double demoWfhDays = 24;

  @override
  Map<String, double> get leaveQuotas => demoLeaveQuota;

  @override
  Future<Allowances?> loadBalancesFor(String employeeId) async => null;

  @override
  Future<Allowances?> saveAllowances(String employeeId, {required Map<String, double> leave, required double wfhDays}) async => null;

  @override
  Future<String> applyDefaultAllowances({double? wfhDays}) async => 'Default allowance given to everyone without one.';

  int _seq = 0;

  @override
  Future<LeaveRequest> addLeaveFor(String employeeId,
          {required String type, required DateTime from, required DateTime to, bool halfDay = false, String reason = ''}) async =>
      LeaveRequest(
        id: 'LA${++_seq}',
        employeeId: employeeId,
        type: type,
        from: from,
        to: to,
        halfDay: halfDay,
        reason: reason,
        status: RequestStatus.approved,
        appliedOn: DateTime.now(),
        reviewerNote: 'Added by admin',
      );

  @override
  Future<WFHRequest> addWfhFor(String employeeId, {required DateTime from, required DateTime to, String reason = ''}) async =>
      WFHRequest(
        id: 'WA${++_seq}',
        employeeId: employeeId,
        from: from,
        to: to,
        reason: reason,
        status: RequestStatus.approved,
        appliedOn: DateTime.now(),
      );

  @override
  Future<void> cancelLeaveFor(LeaveRequest request) async {}

  @override
  Future<WFHRequest> cancelWfhFor(WFHRequest request) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (request.from.isBefore(today)) {
      return WFHRequest(
        id: request.id,
        employeeId: request.employeeId,
        from: request.from,
        to: today.subtract(const Duration(days: 1)),
        reason: request.reason,
        status: RequestStatus.approved,
        appliedOn: request.appliedOn,
      );
    }
    return WFHRequest(
      id: request.id,
      employeeId: request.employeeId,
      from: request.from,
      to: request.to,
      reason: request.reason,
      status: RequestStatus.rejected,
      appliedOn: request.appliedOn,
    );
  }

  @override
  Future<void> saveDepartment(Department department, {bool isNew = false}) async {}

  @override
  Future<void> saveBranch(Branch branch, {bool isNew = false}) async {}

  @override
  Future<void> saveShift(Shift shift, {bool isNew = false}) async {}

  @override
  Future<void> saveHoliday(Holiday holiday) async {}

  @override
  Future<void> deleteHoliday(Holiday holiday) async {}

  @override
  Future<void> saveAnnouncement(Announcement announcement, {bool isNew = false}) async {}

  @override
  Future<void> publishAnnouncement(Announcement announcement) async {}

  @override
  Future<void> markNotificationRead(AppNotification notification) async {}

  @override
  Future<void> markAllNotificationsRead() async {}

  @override
  Future<void> deleteDocument(DocumentItem document) async {}

  @override
  Future<DocumentItem> uploadDocument({required String title, required String category, required String filename, required List<int> bytes}) async {
    final ext = filename.contains('.') ? filename.split('.').last.toUpperCase() : 'FILE';
    final kb = (bytes.length / 1024).ceil();
    return DocumentItem(
      id: 'DOC${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      category: category,
      updated: DateTime.now(),
      size: kb >= 1024 ? '${(kb / 1024).toStringAsFixed(1)} MB' : '$kb KB',
      extension: ext,
    );
  }

  @override
  Future<void> downloadDocument(DocumentItem document, String savePath) async =>
      throw RepoWriteException('Downloads need the live server (the demo has no files).');

  @override
  Future<void> saveExpense(Expense expense, {bool isNew = false}) async {}

  @override
  Future<void> saveAsset(Asset asset, {bool isNew = false}) async {}

  @override
  Future<void> assignAsset(Asset asset, String? employeeId) async {}

  @override
  Future<void> saveTicket(Ticket ticket, {bool isNew = false}) async {}

  @override
  Future<void> replyTicket(Ticket ticket, String text) async {}

  @override
  Future<void> setTicketStatus(Ticket ticket, String status) async {}

  /// Demo: settings live in memory for the session.
  final Map<String, String> _companySettings = {};

  @override
  Future<Map<String, String>> loadCompanySettings() async => Map.of(_companySettings);

  @override
  Future<void> saveCompanySettings(Map<String, Object?> settings) async {
    settings.forEach((k, v) => _companySettings[k] = '${v ?? ''}');
  }
}
