import 'dart:typed_data';

import 'dart:async';
import 'dart:math' as math;

import 'package:office_management/core/common.dart';

import '../repositories/app_repository.dart';
import '../repositories/mock_app_repository.dart';

/// Holds all demo data and business rules.
///
/// Flow: UI -> AppController -> AppRepository (mock now, REST API later).
class AppController extends ChangeNotifier {
  AppController(this._repo);

  final AppRepository _repo;

  /// User-facing messages for writes the backend rejected. The app root shows
  /// each one as an error snackbar; the local change has already been undone.
  Stream<String> get writeErrors => _writeErrors.stream;
  final _writeErrors = StreamController<String>.broadcast();

  @override
  void dispose() {
    _requestsTimer?.cancel();
    _writeErrors.close();
    super.dispose();
  }

  int _writesInFlight = 0;

  /// Runs a repository write. On failure runs [undo] (to roll back the
  /// optimistic local change), reports the error and returns false.
  Future<bool> _persist(Future<void> Function() write, {void Function()? undo}) async {
    _writesInFlight++;
    try {
      await write();
      return true;
    } catch (e) {
      undo?.call();
      final msg = e is RepoWriteException ? e.message : 'Something went wrong while saving. Please try again.';
      if (!_writeErrors.isClosed) _writeErrors.add(msg);
      notifyListeners();
      return false;
    } finally {
      _writesInFlight--;
    }
  }

  // ------------------------------------------------- live approval queues

  Timer? _requestsTimer;
  bool _requestsLoading = false;

  /// How often managers / HR re-check for new requests while the app is open.
  static const requestsPollEvery = Duration(seconds: 30);

  /// Reloads just the leave / WFH / correction requests so a request someone
  /// sent a moment ago shows in "Awaiting approval", the Pending approvals
  /// card and the Approval Center without a manual refresh. Skipped while
  /// the app is in the background, during a full load, or while an
  /// approve / reject is being saved (so it can't undo it on screen).
  Future<void> refreshRequests() async {
    final role = _role;
    if (role == null || role == UserRole.employee || !loaded || _loading != null || _writesInFlight > 0 || _requestsLoading) return;
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    _requestsLoading = true;
    final gen = _generation;
    try {
      final r = await _repo.loadRequests();
      if (r == null || gen != _generation || _loading != null || _writesInFlight > 0) return;
      leaves = r.leaves;
      wfhRequests = r.wfh;
      regularizations = r.regularizations;
      notifyListeners();
    } finally {
      _requestsLoading = false;
    }
  }

  bool _holidaysLoading = false;

  /// Fetches the holiday list again (called when a holiday screen opens), so
  /// holidays added on the admin website show without a full reload.
  Future<void> refreshHolidays() async {
    if (_role == null || !loaded || _holidaysLoading) return;
    _holidaysLoading = true;
    final gen = _generation;
    try {
      final list = await _repo.loadHolidays();
      if (list == null || gen != _generation) return;
      holidays = list..sort((a, b) => a.date.compareTo(b.date));
      notifyListeners();
    } finally {
      _holidaysLoading = false;
    }
  }

  void _startRequestsPolling(UserRole role) {
    _requestsTimer?.cancel();
    _requestsTimer = role == UserRole.employee || _repo is MockAppRepository
        ? null
        : Timer.periodic(requestsPollEvery, (_) => unawaited(refreshRequests()));
  }

  bool loading = false;
  bool loaded = false;
  String? error;

  UserRole? _role;
  String _meId = '';

  List<Employee> employees = [];
  List<Department> departments = [];
  List<Branch> branches = [];
  List<Shift> shifts = [];
  List<LeaveBalance> apiBalances = [];
  List<Holiday> holidays = [];
  List<Attendance> attendance = [];
  List<LeaveRequest> leaves = [];
  List<WFHRequest> wfhRequests = [];
  List<RegularizationRequest> regularizations = [];
  List<Announcement> announcements = [];
  List<AppNotification> notifications = [];
  List<DocumentItem> documents = [];
  List<Payslip> payslips = [];
  List<Expense> expenses = [];
  List<Meeting> meetings = [];
  List<Asset> assets = [];
  List<Ticket> tickets = [];
  List<AuditLog> auditLogs = [];

  int _seq = 500;
  String _newId(String prefix) => '$prefix${++_seq}';

  // ------------------------------------------------------------ lookup index
  //
  // Screens call [employeeById], [statusOn], [recordOn], ... once per row and
  // per day (attendance board, dashboards' 7-day charts, reports), so linear
  // scans made those builds O(employees x days x records). These indexes make
  // each lookup O(1). They are rebuilt lazily: dropped on every
  // [notifyListeners] and whenever the list instance or its length changes.

  Map<String, Employee>? _empIndex;
  List<Employee>? _empIndexList;
  int _empIndexLen = -1;

  Map<String, Attendance>? _attIndex;
  List<Attendance>? _attIndexList;
  int _attIndexLen = -1;

  List<ApprovalItem>? _approvalsCache;

  @override
  void notifyListeners() {
    _empIndex = null;
    _attIndex = null;
    _approvalsCache = null;
    _defaultShiftCache = null;
    super.notifyListeners();
  }

  Map<String, Employee> get _employeesById {
    final cached = _empIndex;
    if (cached != null && identical(_empIndexList, employees) && _empIndexLen == employees.length) return cached;
    _empIndexList = employees;
    _empIndexLen = employees.length;
    return _empIndex = {for (final e in employees) e.id: e};
  }

  static String _dayKey(String empId, DateTime d) => '$empId|${d.year}-${d.month}-${d.day}';

  Map<String, Attendance> get _attendanceByDay {
    final cached = _attIndex;
    if (cached != null && identical(_attIndexList, attendance) && _attIndexLen == attendance.length) return cached;
    _attIndexList = attendance;
    _attIndexLen = attendance.length;
    final map = <String, Attendance>{};
    for (final a in attendance) {
      // First record wins, matching the previous linear-scan behaviour.
      map.putIfAbsent(_dayKey(a.employeeId, a.date), () => a);
    }
    return _attIndex = map;
  }

  // ---------------------------------------------------------------- session

  UserRole? get role => _role;

  Future<void> start(UserRole role) {
    _role = role;
    _meId = _repo.userIdFor(role);
    _startRequestsPolling(role);
    return load(force: true);
  }

  void reset() {
    _requestsTimer?.cancel();
    _requestsTimer = null;
    _role = null;
    _meId = '';
    _balancesByEmp.clear();
    _localAllowances.clear();
    myWfhBalance = null;
    apiBalances = [];
    loaded = false;
    loading = false;
    error = null;
    _loadedAt = null;
    _loading = null;
    _generation++; // results of a load still in flight are discarded
    notifyListeners();
  }

  /// While data is younger than this, `load()` is a no-op — screens and
  /// widget rebuilds can call it freely without hitting the network.
  /// Pass `force: true` to always refetch (sign-in, manual refresh).
  Duration dataFreshFor = const Duration(minutes: 2);

  DateTime? _loadedAt;
  Future<void>? _loading;

  /// Bumped on [reset] so a load started for a previous session never
  /// overwrites the data of the next one.
  int _generation = 0;

  Future<void> load({bool force = false}) {
    // Single-flight: concurrent callers share one in-flight load.
    final running = _loading;
    if (running != null) return running;
    if (!force &&
        loaded &&
        _loadedAt != null &&
        DateTime.now().difference(_loadedAt!) < dataFreshFor) {
      return Future.value();
    }
    final f = _load(silent: false);
    _loading = f;
    return f.whenComplete(() {
      if (identical(_loading, f)) _loading = null;
    });
  }

  /// Refetches everything from the server, bypassing the HTTP response cache,
  /// so changes made elsewhere (e.g. shift times edited in the admin panel)
  /// show up. Used by pull-to-refresh and when the app returns to the
  /// foreground. If it fails, the data already on screen is kept.
  Future<void> refresh() {
    if (_role == null) return Future.value();
    final running = _loading;
    if (running != null) return running;
    _repo.clearCache();
    final f = _load(silent: loaded);
    _loading = f;
    return f.whenComplete(() {
      if (identical(_loading, f)) _loading = null;
    });
  }

  Future<void> _load({required bool silent}) async {
    final gen = _generation;
    loading = true;
    if (!silent) error = null;
    notifyListeners();
    try {
      final s = await _repo.load();
      if (gen != _generation) return; // signed out meanwhile
      employees = s.employees;
      departments = s.departments;
      branches = s.branches;
      shifts = s.shifts;
      holidays = s.holidays;
      attendance = s.attendance;
      leaves = s.leaves;
      wfhRequests = s.wfhRequests;
      regularizations = s.regularizations;
      announcements = s.announcements;
      notifications = s.notifications;
      documents = s.documents;
      payslips = s.payslips;
      expenses = s.expenses;
      meetings = s.meetings;
      assets = s.assets;
      tickets = s.tickets;
      auditLogs = s.auditLogs;
      apiBalances = s.leaveBalances;
      myWfhBalance = s.wfhBalance;
      _balancesByEmp.clear();
      _fetchedRanges.clear();
      _assetImages.clear();
      loaded = true;
      _loadedAt = DateTime.now();
    } catch (e) {
      if (gen != _generation) return;
      // A background refresh that fails keeps the data already on screen.
      if (!silent) error = 'Could not load data. Please check your connection and try again.';
    }
    loading = false;
    notifyListeners();
  }

  /// Makes sure departments, branches and shifts are loaded (the full [load]
  /// swallows per-endpoint failures). Returns an error message, or null.
  Future<String?> ensureOrgLookups({bool force = false}) async {
    if (!force && departments.isNotEmpty && branches.isNotEmpty && shifts.isNotEmpty) return null;
    final gen = _generation;
    try {
      final l = await _repo.loadOrgLookups();
      if (gen != _generation) return null;
      departments = l.departments;
      branches = l.branches;
      shifts = l.shifts;
      notifyListeners();
      return null;
    } catch (e) {
      debugPrint('ensureOrgLookups failed: $e');
      return 'Could not load departments, branches and shifts. Check your connection and try again.';
    }
  }

  // ---------------------------------------------------------------- lookups

  Employee get me =>
      _employeesById[_meId] ??
      (employees.isNotEmpty
          ? employees.first
          : Employee(
                id: 'me',
                name: 'User',
                email: '',
                phone: '',
                department: '',
                designation: '',
                branch: '',
                shift: '',
                joinDate: DateTime.now(),
              ));

  Employee? employeeById(String id) => _employeesById[id];

  String nameOf(String id) => employeeById(id)?.name ?? 'Unknown';

  static final _fallbackShift =
      Shift(id: '0', name: 'General', startHour: 9, startMinute: 0, endHour: 18, endMinute: 0);

  /// The employee's assigned shift. Someone with no (or an unknown) shift gets
  /// the company's usual shift: the one most employees are on, or the only
  /// one defined. The hard-coded 9:00-18:00 is a last resort for when the
  /// server returned no shifts at all.
  Shift shiftOf(Employee e) {
    for (final s in shifts) {
      if (s.name == e.shift) return s;
    }
    return _defaultShift;
  }

  Shift? _defaultShiftCache;

  Shift get _defaultShift {
    final cached = _defaultShiftCache;
    if (cached != null) return cached;
    if (shifts.isEmpty) return _fallbackShift;
    final counts = <String, int>{};
    for (final e in employees) {
      if (e.shift.isNotEmpty) counts[e.shift] = (counts[e.shift] ?? 0) + 1;
    }
    var best = shifts.first;
    var bestCount = -1;
    for (final s in shifts) {
      final n = counts[s.name] ?? 0;
      if (n > bestCount) (best, bestCount) = (s, n);
    }
    return _defaultShiftCache = best;
  }

  List<Employee> get team => employees.where((e) => e.managerId == _meId).toList();

  Set<String> get teamIds => team.map((e) => e.id).toSet();

  Set<String> get allIds => employees.map((e) => e.id).toSet();

  List<Employee> get managers {
    final list =
        employees.where((e) => e.role != UserRole.employee || employees.any((x) => x.managerId == e.id)).toList();
    return list.isEmpty ? employees : list;
  }

  int employeeCountIn(String department) => employees.where((e) => e.department == department).length;
  int employeeCountAt(String branch) => employees.where((e) => e.branch == branch).length;

  // ------------------------------------------------------------- attendance

  Attendance? _todayFor(String empId) => recordOn(empId, DateTime.now());

  Attendance? get myToday => _todayFor(_meId);

  /// When to remind me to check out: my shift end today, while I'm checked in
  /// and haven't checked out (also during a break). Null otherwise.
  DateTime? get checkOutReminderAt {
    final a = myToday;
    if (a == null || a.checkIn == null || a.checkOut != null) return null;
    return shiftWindow(_meId, a.date).end;
  }

  WorkState get workState {
    final a = myToday;
    if (a == null || a.checkIn == null) return WorkState.notStarted;
    if (a.checkOut != null) return WorkState.completed;
    if (a.breaks.isNotEmpty && a.breaks.last.end == null) return WorkState.onBreak;
    return WorkState.working;
  }

  List<Attendance> attendanceFor(String empId) {
    final list = attendance.where((a) => a.employeeId == empId).toList();
    list.sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  List<Attendance> get myAttendance => attendanceFor(_meId);

  Attendance? attendanceById(String id) {
    for (final a in attendance) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// Attendance status of an employee on a given day (absent when no record).
  /// A day with no record is a holiday when one is set for it, else absent.
  AttendanceStatus statusOn(String empId, DateTime d) =>
      recordOn(empId, d)?.status ?? (isHoliday(d) ? AttendanceStatus.holiday : AttendanceStatus.absent);

  /// Holiday dates (date only), from the list HR / Admin keep.
  Set<DateTime> get holidayDates => {for (final h in holidays) dateOnly(h.date)};

  bool isHoliday(DateTime d) => holidays.any((h) => sameDay(h.date, d));

  /// The holiday on [d], if any.
  Holiday? holidayOn(DateTime d) => holidays.where((h) => sameDay(h.date, d)).firstOrNull;

  /// Holidays from today on, soonest first.
  List<Holiday> get upcomingHolidays {
    final today = dateOnly(DateTime.now());
    return holidays.where((h) => !dateOnly(h.date).isBefore(today)).toList()..sort((a, b) => a.date.compareTo(b.date));
  }

  /// Leave days of [from]..[to]: Mon - Fri that are not holidays (0.5 for a
  /// half day on a working day). Same rule as the server.
  double leaveDaysBetween(DateTime from, DateTime to, {bool halfDay = false}) {
    final skip = holidayDates;
    var n = 0;
    for (var d = dateOnly(from); !d.isAfter(dateOnly(to)); d = DateTime(d.year, d.month, d.day + 1)) {
      if (d.weekday < DateTime.saturday && !skip.contains(d)) n++;
    }
    return halfDay ? (n > 0 ? 0.5 : 0) : n.toDouble();
  }

  Attendance? recordOn(String empId, DateTime d) => _attendanceByDay[_dayKey(empId, d)];

  List<Attendance> attendanceBetween(DateTime from, DateTime to, {Set<String>? ids}) {
    final a = dateOnly(from);
    final b = dateOnly(to);
    return attendance
        .where((r) => !r.date.isBefore(a) && !r.date.isAfter(b) && (ids == null || ids.contains(r.employeeId)))
        .toList();
  }

  /// Ranges already fetched by [ensureAttendanceFor] ("empId|from|to");
  /// cleared on every full load.
  final Set<String> _fetchedRanges = {};

  /// Makes sure [empId]'s attendance for [from]..[to] is loaded (the startup
  /// load only covers the last few months). Merges the server rows into
  /// [attendance]; today's record (with its live breaks) is kept as is.
  /// Returns an error message, or null.
  bool hasAttendanceRange(String empId, DateTime from, DateTime to) =>
      _fetchedRanges.contains('$empId|${dateOnly(from)}|${dateOnly(to)}');

  Future<String?> ensureAttendanceFor(String empId, DateTime from, DateTime to) async {
    final key = '$empId|${dateOnly(from)}|${dateOnly(to)}';
    if (_fetchedRanges.contains(key)) return null;
    final gen = _generation;
    try {
      final rows = await _repo.loadAttendanceFor(empId, from, to);
      if (gen != _generation) return null;
      _fetchedRanges.add(key);
      if (rows.isEmpty) return null;
      final office = employeeById(empId)?.branch;
      final now = DateTime.now();
      final merged = [...attendance];
      for (final r in rows) {
        if (office != null && office.isNotEmpty) r.office = office;
        final i = merged.indexWhere((a) => a.id == r.id || (a.employeeId == r.employeeId && sameDay(a.date, r.date)));
        if (i < 0) {
          merged.add(r);
        } else if (!sameDay(r.date, now)) {
          merged[i] = r;
        }
      }
      attendance = merged;
      notifyListeners();
      return null;
    } catch (e) {
      debugPrint('ensureAttendanceFor failed: $e');
      return 'Could not load attendance for this period. Check your connection and try again.';
    }
  }

  /// Office-wide work-from-home weekday (matches the API's default
  /// `attendance.wfh_weekdays` setting).
  static const wfhWeekday = DateTime.wednesday;

  /// WFH day for [empId]: every Wednesday, or a date covered by an approved
  /// WFH request. On these days check-in/out works from anywhere (the API
  /// skips the office geofence) and the day is recorded as WFH.
  bool isWfhDay(String empId, DateTime day) {
    final d = dateOnly(day);
    if (d.weekday == wfhWeekday) return true;
    return wfhRequests.any((r) =>
        r.employeeId == empId &&
        r.status == RequestStatus.approved &&
        !d.isBefore(dateOnly(r.from)) &&
        !d.isAfter(dateOnly(r.to)));
  }

  bool get isMyWfhToday => isWfhDay(_meId, DateTime.now());

  /// Shift of [empId] (the company's usual shift when unknown).
  Shift shiftFor(String empId) {
    final e = employeeById(empId);
    return e == null ? _defaultShift : shiftOf(e);
  }

  /// Start and end of [empId]'s shift on [day]; the end is on the next day
  /// for a night shift that runs past midnight.
  ({DateTime start, DateTime end}) shiftWindow(String empId, DateTime day) {
    final s = shiftFor(empId);
    final start = DateTime(day.year, day.month, day.day, s.startHour, s.startMinute);
    var end = DateTime(day.year, day.month, day.day, s.endHour, s.endMinute);
    if (!end.isAfter(start)) end = end.add(const Duration(days: 1));
    return (start: start, end: end);
  }

  /// Status a day gets for a check-in at [checkIn], matching the API's rule:
  /// WFH on a WFH day, late after shift start + grace, otherwise present.
  AttendanceStatus punchStatus(String empId, DateTime day, DateTime checkIn) {
    if (isWfhDay(empId, day)) return AttendanceStatus.wfh;
    final limit = shiftWindow(empId, day).start.add(Duration(minutes: shiftFor(empId).graceMinutes));
    return checkIn.isAfter(limit) ? AttendanceStatus.late : AttendanceStatus.present;
  }

  /// Adds the distance from the employee's branch office to a GPS fix.
  PunchLocation? _withDistance(PunchLocation? loc, Employee e) {
    if (loc == null || !loc.isReal) return null;
    Branch? b;
    for (final x in branches) {
      if (x.name == e.branch) b = x;
    }
    final lat = b?.latitude, lng = b?.longitude;
    return PunchLocation(
      latitude: loc.latitude,
      longitude: loc.longitude,
      accuracyMeters: loc.accuracyMeters,
      officeName: b?.name,
      distanceFromOfficeMeters:
          lat == null || lng == null ? null : distanceMeters(lat, lng, loc.latitude, loc.longitude).round(),
    );
  }

  /// Great-circle (haversine) distance in metres.
  static double distanceMeters(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371000.0;
    double rad(double d) => d * math.pi / 180;
    final dLat = rad(lat2 - lat1), dLng = rad(lng2 - lng1);
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLng / 2), 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  bool _punching = false;

  /// Checks in for today. Returns false (and changes nothing) when the user
  /// is already checked in / done for the day, a punch is still in progress,
  /// or the server rejected it.
  Future<bool> checkIn({PunchLocation? location}) async {
    if (_punching || workState != WorkState.notStarted) return false;
    _punching = true;
    try {
      final now = DateTime.now();
      final e = me;
      final rec = Attendance(
        id: 'A-${e.id}-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}',
        employeeId: e.id,
        date: dateOnly(now),
        status: punchStatus(e.id, now, now),
        checkIn: now,
        office: e.branch,
      )
        ..punchLocation = location
        ..checkInLocation = _withDistance(location, e);
      final previous = attendance.where((a) => a.id == rec.id).toList();
      attendance.removeWhere((a) => a.id == rec.id);
      attendance.add(rec);
      notifyListeners();
      final ok = await _persist(() => _repo.saveAttendance(rec), undo: () {
        attendance.remove(rec);
        attendance.addAll(previous);
      });
      if (!ok) return false;
      _addNotification('Checked in', 'You checked in at ${Fmt.time(now)}.', 'attendance');
      notifyListeners();
      return true;
    } finally {
      _punching = false;
    }
  }

  Future<bool> startBreak() async {
    final a = myToday;
    if (_punching || a == null || workState != WorkState.working) return false;
    _punching = true;
    try {
      final b = AttendanceBreak(start: DateTime.now());
      a.breaks.add(b);
      notifyListeners();
      return await _persist(() => _repo.saveAttendance(a), undo: () => a.breaks.remove(b));
    } finally {
      _punching = false;
    }
  }

  Future<bool> endBreak() async {
    final a = myToday;
    if (_punching || a == null || workState != WorkState.onBreak) return false;
    _punching = true;
    try {
      final b = a.breaks.last;
      b.end = DateTime.now();
      notifyListeners();
      return await _persist(() => _repo.saveAttendance(a), undo: () => b.end = null);
    } finally {
      _punching = false;
    }
  }

  Future<bool> checkOut({PunchLocation? location}) async {
    final a = myToday;
    if (_punching || a == null || a.checkIn == null || a.checkOut != null) return false;
    _punching = true;
    try {
      final now = DateTime.now();
      final openBreak = a.breaks.isNotEmpty && a.breaks.last.end == null ? a.breaks.last : null;
      openBreak?.end = now;
      final prevOutLocation = a.checkOutLocation;
      a.checkOut = now;
      a.punchLocation = location;
      a.checkOutLocation = _withDistance(location, me);
      notifyListeners();
      final ok = await _persist(() => _repo.saveAttendance(a), undo: () {
        a.checkOut = null;
        a.checkOutLocation = prevOutLocation;
        openBreak?.end = null;
      });
      if (!ok) return false;
      _addNotification('Checked out', 'Day completed - ${Fmt.duration(a.worked)} worked.', 'attendance');
      notifyListeners();
      return true;
    } finally {
      _punching = false;
    }
  }

  /// QR scan: toggles between check-in and check-out. Returns the message to
  /// show, or null when the punch failed (the error is already reported).
  Future<String?> qrScan({PunchLocation? location}) async {
    switch (workState) {
      case WorkState.notStarted:
        if (!await checkIn(location: location)) return null;
        return 'Checked in successfully at ${Fmt.time(myToday?.checkIn)}.';
      case WorkState.working:
      case WorkState.onBreak:
        if (!await checkOut(location: location)) return null;
        return 'Checked out successfully at ${Fmt.time(myToday?.checkOut)}.';
      case WorkState.completed:
        return 'Your attendance for today is already completed.';
    }
  }

  // ------------------------------------------------------------- leave / WFH

  /// Suggested yearly allowance per leave type: the leave types' "Max days /
  /// year" (admin website). Only prefills HR's allowance form; what an
  /// employee may take is the allowance HR set for them ([balancesFor]).
  Map<String, double> get leaveQuota => _repo.leaveQuotas;

  /// Leave types offered by the backend in API mode; demo quota in mock mode.
  List<String> get leaveTypes =>
      _repo.leaveTypeNames.isNotEmpty ? _repo.leaveTypeNames : leaveQuota.keys.toList();

  /// Balances fetched from the server per employee (HR viewing a profile,
  /// or my own after a request).
  final Map<String, Allowances> _balancesByEmp = {};

  /// Mock mode only: allowances HR set on this phone (no server).
  final Map<String, ({Map<String, double> leave, double wfh})> _localAllowances = {};

  /// My yearly WFH allowance from the server (null in mock mode / unknown).
  LeaveBalance? myWfhBalance;

  bool get _isMock => _repo is MockAppRepository;

  /// Expense / ticket categories for dropdowns (API lookups, demo in mock).
  List<String> get expenseCategories =>
      _repo.expenseCategoryNames.isNotEmpty ? _repo.expenseCategoryNames : const ['Travel', 'Meals', 'Equipment', 'Training', 'Software', 'Office'];

  List<String> get ticketCategories =>
      _repo.ticketCategoryNames.isNotEmpty ? _repo.ticketCategoryNames : const ['HR', 'Manager', 'Super Admin'];

  List<LeaveRequest> leavesFor(String empId) {
    final l = leaves.where((r) => r.employeeId == empId).toList();
    l.sort((a, b) => b.from.compareTo(a.from));
    return l;
  }

  /// [empId]'s leave balance per type for this year: the allowance HR set
  /// (0 until set), minus approved and pending days. Empty while the
  /// server's numbers are not known yet.
  List<LeaveBalance> balancesFor(String empId) {
    final fetched = _balancesByEmp[empId];
    if (fetched != null) return fetched.leave;
    if (empId == _meId && apiBalances.isNotEmpty) return apiBalances;
    if (!_isMock) return const [];
    // Mock mode: work it out from the requests on the phone.
    final year = DateTime.now().year;
    final allowance = _localAllowances[empId]?.leave ?? leaveQuota;
    final mine = leaves.where((l) => l.employeeId == empId && l.from.year == year);
    return [
      for (final type in leaveTypes)
        () {
          double used = 0, pending = 0;
          for (final l in mine.where((l) => l.type == type)) {
            if (l.status == RequestStatus.approved) used += l.days;
            if (l.status == RequestStatus.pending) pending += l.days;
          }
          return LeaveBalance(type: type, total: allowance[type] ?? 0, used: used, pending: pending);
        }(),
    ];
  }

  /// WFH days of [from]..[to] that use the allowance: weekdays, not the
  /// company-wide WFH weekday and not a holiday (same rule as the server).
  static double wfhCountedDays(DateTime from, DateTime to, {int? year, Set<DateTime> holidays = const {}}) {
    var n = 0;
    for (var d = dateOnly(from); !d.isAfter(dateOnly(to)); d = DateTime(d.year, d.month, d.day + 1)) {
      if (year != null && d.year != year) continue;
      if (d.weekday >= DateTime.saturday || d.weekday == wfhWeekday || holidays.contains(d)) continue;
      n++;
    }
    return n.toDouble();
  }

  /// [empId]'s yearly work-from-home allowance and what is left of it.
  /// Null while the server's numbers are not known yet.
  LeaveBalance? wfhBalanceFor(String empId) {
    final fetched = _balancesByEmp[empId];
    if (fetched != null) return fetched.wfh;
    if (empId == _meId && myWfhBalance != null) return myWfhBalance;
    if (!_isMock) return null;
    final year = DateTime.now().year;
    double used = 0, pending = 0;
    for (final w in wfhRequests.where((w) => w.employeeId == empId)) {
      final n = wfhCountedDays(w.from, w.to, year: year, holidays: holidayDates);
      if (w.status == RequestStatus.approved) used += n;
      if (w.status == RequestStatus.pending) pending += n;
    }
    return LeaveBalance(
      type: 'Work from home',
      total: _localAllowances[empId]?.wfh ?? MockAppRepository.demoWfhDays,
      used: used,
      pending: pending,
    );
  }

  /// Why I can't apply for leave right now (nothing left of any allowance),
  /// or null when I can. The server checks again on submit.
  String? get leaveBlockedReason {
    final b = balancesFor(_meId);
    if (b.isEmpty || b.any((x) => !x.exhausted)) return null;
    final year = DateTime.now().year;
    return b.every((x) => x.total <= 0)
        ? 'Your leave allowance for $year has not been set yet. Please contact HR.'
        : 'You have no leave left for $year (0 days remaining). Please contact HR if you need more.';
  }

  /// Why I can't take [type] (its allowance is used up), or null.
  String? leaveTypeBlockedReason(String type) {
    for (final b in balancesFor(_meId)) {
      if (b.type != type || !b.exhausted) continue;
      final year = DateTime.now().year;
      return b.total <= 0
          ? 'You have no $type allowance for $year. Please contact HR.'
          : 'You have used all your $type for $year (0 of ${_n(b.total)} days left).';
    }
    return null;
  }

  /// Why I can't request work from home (allowance used up), or null.
  String? get wfhBlockedReason {
    final b = wfhBalanceFor(_meId);
    if (b == null || !b.exhausted) return null;
    final year = DateTime.now().year;
    return b.total <= 0
        ? 'Your work from home allowance for $year has not been set yet. Please contact HR.'
        : 'You have used all your work from home days for $year (0 of ${_n(b.total)} left).';
  }

  static String _n(double v) => v % 1 == 0 ? v.toInt().toString() : v.toString();

  /// Fetches [empId]'s leave and WFH balances from the server (no-op in
  /// mock mode).
  Future<void> ensureBalancesFor(String empId) async {
    final gen = _generation;
    final b = await _repo.loadBalancesFor(empId);
    if (b == null || gen != _generation) return;
    _storeAllowances(empId, b);
    notifyListeners();
  }

  void _storeAllowances(String empId, Allowances b) {
    _balancesByEmp[empId] = b;
    if (empId == _meId) {
      apiBalances = b.leave;
      myWfhBalance = b.wfh;
    }
  }

  /// HR sets [empId]'s allowance for this year: days per leave type and
  /// WFH days. Returns false when it was refused (error reported).
  Future<bool> saveAllowances(String empId, {required Map<String, double> leave, required double wfhDays}) async {
    Allowances? saved;
    if (!await _persist(() async => saved = await _repo.saveAllowances(empId, leave: leave, wfhDays: wfhDays))) return false;
    if (saved != null) {
      _storeAllowances(empId, saved!);
    } else {
      _localAllowances[empId] = (leave: {...leaveQuota, ...leave}, wfh: wfhDays);
    }
    notifyListeners();
    return true;
  }

  /// HR gives everyone without an allowance this year the default (each
  /// leave type's "Max days / year" and [wfhDays] WFH days). Returns the
  /// result message, or null when it failed (error reported).
  Future<String?> applyDefaultAllowances({double? wfhDays}) async {
    String? message;
    if (!await _persist(() async => message = await _repo.applyDefaultAllowances(wfhDays: wfhDays))) return null;
    if (_isMock) {
      for (final e in employees) {
        _localAllowances.putIfAbsent(e.id, () => (leave: {...leaveQuota}, wfh: wfhDays ?? MockAppRepository.demoWfhDays));
      }
    }
    _balancesByEmp.clear();
    notifyListeners();
    unawaited(ensureBalancesFor(_meId));
    return message;
  }

  /// True when the signed-in user may add / cancel leave and WFH for others.
  bool get canManageLeave => _role == UserRole.hr;

  /// HR adds already-approved leave for [empId]. Returns false when it was
  /// refused (the error has been reported).
  Future<bool> addLeaveFor(
    String empId, {
    required String type,
    required DateTime from,
    required DateTime to,
    bool halfDay = false,
    String reason = '',
  }) async {
    for (final l in leaves) {
      if (l.employeeId == empId && l.status != RequestStatus.rejected && _overlaps(l.from, l.to, from, to)) {
        _writeErrors.add('${employeeById(empId)?.name ?? 'This employee'} already has ${l.type} on these dates.');
        return false;
      }
    }
    final need = leaveDaysBetween(from, to, halfDay: halfDay);
    for (final b in balancesFor(empId)) {
      if (b.type == type && b.limited && need > b.remaining) {
        final who = employeeById(empId)?.name ?? 'This employee';
        _writeErrors.add(b.total <= 0
            ? '$who has no $type allowance this year. Set their allowance first.'
            : '$who has only ${_n(b.remaining)} of ${_n(b.total)} days of $type left.');
        return false;
      }
    }
    LeaveRequest? created;
    if (!await _persist(() async => created = await _repo.addLeaveFor(empId, type: type, from: from, to: to, halfDay: halfDay, reason: reason))) {
      return false;
    }
    leaves.add(created!);
    _balancesByEmp.remove(empId);
    notifyListeners();
    unawaited(ensureBalancesFor(empId));
    return true;
  }

  /// HR cancels approved leave; the days go back to the balance.
  Future<bool> cancelLeaveFor(LeaveRequest r) async {
    if (!await _persist(() => _repo.cancelLeaveFor(r))) return false;
    r.status = RequestStatus.rejected;
    r.reviewerNote = 'Cancelled';
    _balancesByEmp.remove(r.employeeId);
    notifyListeners();
    unawaited(ensureBalancesFor(r.employeeId));
    return true;
  }

  /// HR adds already-approved work from home for [empId] (today or later).
  Future<bool> addWfhFor(String empId, {required DateTime from, required DateTime to, String reason = ''}) async {
    if (dateOnly(from).isBefore(dateOnly(DateTime.now()))) {
      _writeErrors.add('Work from home can start today at the earliest. For a past day, correct the attendance instead.');
      return false;
    }
    for (final w in wfhRequests) {
      if (w.employeeId == empId && w.status == RequestStatus.approved && _overlaps(w.from, w.to, from, to)) {
        _writeErrors.add('${employeeById(empId)?.name ?? 'This employee'} is already working from home on some of these dates.');
        return false;
      }
    }
    final bal = wfhBalanceFor(empId);
    final need = wfhCountedDays(from, to, year: from.year, holidays: holidayDates);
    if (bal != null && from.year == DateTime.now().year && need > bal.remaining) {
      final who = employeeById(empId)?.name ?? 'This employee';
      _writeErrors.add(bal.total <= 0
          ? '$who has no work from home allowance this year. Set their allowance first.'
          : '$who has only ${_n(bal.remaining)} of ${_n(bal.total)} work from home days left.');
      return false;
    }
    WFHRequest? created;
    if (!await _persist(() async => created = await _repo.addWfhFor(empId, from: from, to: to, reason: reason))) return false;
    wfhRequests.add(created!);
    _balancesByEmp.remove(empId);
    notifyListeners();
    unawaited(ensureBalancesFor(empId));
    return true;
  }

  /// HR cancels approved WFH that hasn't ended (WFH already under way now
  /// ends yesterday instead).
  Future<bool> cancelWfhFor(WFHRequest w) async {
    WFHRequest? updated;
    if (!await _persist(() async => updated = await _repo.cancelWfhFor(w))) return false;
    final i = wfhRequests.indexOf(w);
    if (i >= 0) wfhRequests[i] = updated!;
    _balancesByEmp.remove(w.employeeId);
    notifyListeners();
    unawaited(ensureBalancesFor(w.employeeId));
    return true;
  }

  List<WFHRequest> wfhFor(String empId) {
    final l = wfhRequests.where((r) => r.employeeId == empId).toList();
    l.sort((a, b) => b.from.compareTo(a.from));
    return l;
  }

  static bool _overlaps(DateTime aFrom, DateTime aTo, DateTime bFrom, DateTime bTo) =>
      !dateOnly(aFrom).isAfter(dateOnly(bTo)) && !dateOnly(bFrom).isAfter(dateOnly(aTo));

  /// The user's pending/approved leave that overlaps [from]..[to], if any.
  LeaveRequest? overlappingLeave(DateTime from, DateTime to) {
    for (final l in leaves) {
      if (l.employeeId == _meId && l.status != RequestStatus.rejected && _overlaps(l.from, l.to, from, to)) return l;
    }
    return null;
  }

  /// The user's pending/approved WFH request that overlaps [from]..[to], if any.
  WFHRequest? overlappingWfh(DateTime from, DateTime to) {
    for (final w in wfhRequests) {
      if (w.employeeId == _meId && w.status != RequestStatus.rejected && _overlaps(w.from, w.to, from, to)) return w;
    }
    return null;
  }

  /// Submits a leave request. Returns false when it overlaps an existing
  /// request or the server rejected it (an error has been reported).
  Future<bool> submitLeave({
    required String type,
    required DateTime from,
    required DateTime to,
    required bool halfDay,
    required String reason,
    required bool attachment,
  }) async {
    if (overlappingLeave(from, to) != null) {
      _writeErrors.add('You already have a leave request for these dates.');
      return false;
    }
    final blocked = leaveTypeBlockedReason(type);
    if (blocked != null) {
      _writeErrors.add(blocked);
      return false;
    }
    final r = LeaveRequest(
      id: _newId('L'),
      employeeId: _meId,
      type: type,
      from: from,
      to: to,
      halfDay: halfDay,
      totalDays: leaveDaysBetween(from, to, halfDay: halfDay),
      reason: reason,
      appliedOn: DateTime.now(),
      hasAttachment: attachment,
    );
    leaves.add(r);
    if (!await _persist(() => _repo.saveLeave(r), undo: () => leaves.remove(r))) return false;
    _addNotification('Leave request submitted', '$type for ${r.days % 1 == 0 ? r.days.toInt() : r.days} day(s) is pending approval.', 'leave');
    notifyListeners();
    unawaited(ensureBalancesFor(_meId));
    return true;
  }

  Future<bool> submitWfh({required DateTime from, required DateTime to, required String reason}) async {
    if (overlappingWfh(from, to) != null) {
      _writeErrors.add('You already have a work from home request for these dates.');
      return false;
    }
    final blocked = wfhBlockedReason;
    if (blocked != null) {
      _writeErrors.add(blocked);
      return false;
    }
    final bal = wfhBalanceFor(_meId);
    final need = wfhCountedDays(from, to, year: from.year, holidays: holidayDates);
    if (bal != null && from.year == DateTime.now().year && need > bal.remaining) {
      _writeErrors.add('You have only ${_n(bal.remaining)} of ${_n(bal.total)} work from home days left; this request needs ${_n(need)}.');
      return false;
    }
    final r = WFHRequest(id: _newId('W'), employeeId: _meId, from: from, to: to, reason: reason, appliedOn: DateTime.now());
    wfhRequests.add(r);
    if (!await _persist(() => _repo.saveWfh(r), undo: () => wfhRequests.remove(r))) return false;
    _addNotification('WFH request submitted', 'Your work from home request is pending approval.', 'leave');
    notifyListeners();
    unawaited(ensureBalancesFor(_meId));
    return true;
  }

  /// Submits a correction. Pass only the time(s) being corrected; a null
  /// [checkIn] / [checkOut] keeps the recorded value (same rule as the API).
  Future<bool> submitRegularization({
    required DateTime date,
    DateTime? checkIn,
    DateTime? checkOut,
    required String reason,
    required bool attachment,
  }) async {
    if (pendingRegularizationOn(date) != null) {
      _writeErrors.add('You already have a pending regularization request for ${Fmt.date(date)}.');
      return false;
    }
    if (checkIn == null && checkOut == null) {
      _writeErrors.add('Enter the check-in or check-out time to correct.');
      return false;
    }
    final rec = recordOn(_meId, date);
    final effIn = checkIn ?? rec?.checkIn;
    final effOut = checkOut ?? rec?.checkOut;
    if (checkOut != null && effIn == null) {
      _writeErrors.add('No check-in is recorded for this day. Enter the check-in time too.');
      return false;
    }
    if (effIn != null && effOut != null && !effOut.isAfter(effIn)) {
      _writeErrors.add('Check-out time must be after check-in time.');
      return false;
    }
    final r = RegularizationRequest(
      id: _newId('R'),
      employeeId: _meId,
      date: date,
      requestedIn: checkIn,
      requestedOut: checkOut,
      reason: reason,
      appliedOn: DateTime.now(),
      hasAttachment: attachment,
    );
    regularizations.add(r);
    if (!await _persist(() => _repo.saveRegularization(r), undo: () => regularizations.remove(r))) return false;
    _addNotification('Regularization submitted', 'Your attendance correction is with your manager.', 'attendance');
    notifyListeners();
    return true;
  }

  List<RegularizationRequest> regularizationsFor(String empId) {
    final l = regularizations.where((r) => r.employeeId == empId).toList();
    l.sort((a, b) {
      final byDate = b.date.compareTo(a.date);
      return byDate != 0 ? byDate : b.appliedOn.compareTo(a.appliedOn);
    });
    return l;
  }

  /// The user's pending regularization request for [day], if any.
  RegularizationRequest? pendingRegularizationOn(DateTime day) {
    for (final r in regularizations) {
      if (r.employeeId == _meId && r.status == RequestStatus.pending && sameDay(r.date, day)) return r;
    }
    return null;
  }

  // --------------------------------------------------------------- approvals

  String _rangeText(DateTime a, DateTime b) => sameDay(a, b) ? Fmt.date(a) : '${Fmt.dateShort(a)} - ${Fmt.date(b)}';

  /// Every approval item, sorted (pending first, then newest). Built once per
  /// data change (cleared in [notifyListeners]); [approvals] filters it.
  List<ApprovalItem> get _allApprovals => _approvalsCache ??= _buildApprovals();

  List<ApprovalItem> approvals({Set<String>? employeeIds, Set<ApprovalKind>? kinds}) => _allApprovals
      .where((a) => (employeeIds == null || employeeIds.contains(a.employeeId)) && (kinds == null || kinds.contains(a.kind)))
      .toList();

  List<ApprovalItem> _buildApprovals() {
    final items = <ApprovalItem>[];
    {
      for (final l in leaves) {
        items.add(ApprovalItem(
          id: l.id,
          kind: ApprovalKind.leave,
          employeeId: l.employeeId,
          title: l.type,
          detail: '${_rangeText(l.from, l.to)}  -  ${l.days % 1 == 0 ? l.days.toInt() : l.days} day(s)',
          reason: l.reason,
          status: l.status,
          appliedOn: l.appliedOn,
        ));
      }
    }
    {
      for (final w in wfhRequests) {
        items.add(ApprovalItem(
          id: w.id,
          kind: ApprovalKind.wfh,
          employeeId: w.employeeId,
          title: 'Work from home',
          detail: '${_rangeText(w.from, w.to)}  -  ${_n(wfhCountedDays(w.from, w.to, holidays: holidayDates))} day(s)',
          reason: w.reason,
          status: w.status,
          appliedOn: w.appliedOn,
        ));
      }
    }
    {
      for (final r in regularizations) {
        items.add(ApprovalItem(
          id: r.id,
          kind: ApprovalKind.regularization,
          employeeId: r.employeeId,
          title: 'Attendance correction',
          detail: '${Fmt.date(r.date)}  -  ${r.describe(Fmt.time)}',
          reason: r.reason,
          status: r.status,
          appliedOn: r.appliedOn,
        ));
      }
    }
    items.sort((a, b) {
      if (a.status == RequestStatus.pending && b.status != RequestStatus.pending) return -1;
      if (b.status == RequestStatus.pending && a.status != RequestStatus.pending) return 1;
      return b.appliedOn.compareTo(a.appliedOn);
    });
    return items;
  }

  int pendingCount({Set<String>? employeeIds}) => _allApprovals
      .where((a) => a.status == RequestStatus.pending && (employeeIds == null || employeeIds.contains(a.employeeId)))
      .length;

  /// Approves or rejects a request. Returns false when the server rejected
  /// the review (the local status is restored and an error is reported).
  Future<bool> reviewApproval(ApprovalItem item, RequestStatus status) async {
    final undo = <void Function()>[];
    final ok = await _persist(() => _applyReview(item, status, undo), undo: () {
      for (final u in undo.reversed) {
        u();
      }
    });
    if (!ok) return false;
    final verb = status == RequestStatus.approved ? 'Approved' : 'Rejected';
    _audit('$verb ${item.kind.label.toLowerCase()} request', '${nameOf(item.employeeId)} - ${item.title}',
        status == RequestStatus.approved ? Icons.check_circle_outline : Icons.cancel_outlined);
    notifyListeners();
    // The server re-evaluates a corrected day (status, shift, worked minutes)
    // and may have created the record: reload so the app shows its values.
    if (item.kind == ApprovalKind.regularization && status == RequestStatus.approved && _repo is! MockAppRepository) {
      unawaited(refresh());
    }
    return true;
  }

  Future<void> _applyReview(ApprovalItem item, RequestStatus status, List<void Function()> undo) async {
    switch (item.kind) {
      case ApprovalKind.leave:
        {
          final r = leaves.firstWhere((l) => l.id == item.id);
          final prev = r.status;
          r.status = status;
          undo.add(() => r.status = prev);
          await _repo.saveLeave(r);
        }
      case ApprovalKind.wfh:
        {
          final r = wfhRequests.firstWhere((w) => w.id == item.id);
          final prev = r.status;
          r.status = status;
          undo.add(() => r.status = prev);
          await _repo.saveWfh(r);
        }
      case ApprovalKind.regularization:
        {
        final r = regularizations.firstWhere((x) => x.id == item.id);
        final prev = r.status;
        r.status = status;
        undo.add(() => r.status = prev);
        if (status == RequestStatus.approved) {
          // Re-evaluated like a punch at the corrected time (same rule as the
          // API). A side that was not corrected keeps its recorded value.
          final existing = recordOn(r.employeeId, r.date);
          final newIn = r.requestedIn ?? existing?.checkIn;
          final newStatus = newIn == null ? (existing?.status ?? AttendanceStatus.absent) : punchStatus(r.employeeId, r.date, newIn);
          if (existing != null) {
            final (oIn, oOut, oStatus, oNote) = (existing.checkIn, existing.checkOut, existing.status, existing.note);
            undo.add(() => existing
              ..checkIn = oIn
              ..checkOut = oOut
              ..status = oStatus
              ..note = oNote);
            existing.checkIn = newIn;
            existing.checkOut = r.requestedOut ?? existing.checkOut;
            existing.status = newStatus;
            existing.note = 'Regularized';
            await _repo.saveAttendance(existing);
          } else {
            final e = employeeById(r.employeeId);
            final rec = Attendance(
              id: 'A-${r.employeeId}-${r.date.year}${r.date.month.toString().padLeft(2, '0')}${r.date.day.toString().padLeft(2, '0')}',
              employeeId: r.employeeId,
              date: dateOnly(r.date),
              status: newStatus,
              checkIn: r.requestedIn,
              checkOut: r.requestedOut,
              office: e?.branch ?? 'Office',
              note: 'Regularized',
            );
            attendance.add(rec);
            undo.add(() => attendance.remove(rec));
            await _repo.saveAttendance(rec);
          }
        }
        await _repo.saveRegularization(r);
        }
    }
  }

  // --------------------------------------------------------------- employees

  Future<Employee> addEmployee({
    required String name,
    required String email,
    required String phone,
    required String gender,
    required String department,
    required String designation,
    required String branch,
    required String shift,
    required String? managerId,
    required DateTime joinDate,
    required String employmentType,
  }) async {
    final next = employees
            .map((e) => int.tryParse(e.id.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
            .fold<int>(1000, (a, b) => a > b ? a : b) +
        1;
    final e = Employee(
      id: 'E$next',
      name: name,
      email: email,
      phone: phone,
      department: department,
      designation: designation,
      branch: branch,
      shift: shift,
      managerId: managerId,
      joinDate: joinDate,
      gender: gender,
      employmentType: employmentType,
      address: branch,
    );
    employees.add(e);
    try {
      await _repo.saveEmployee(e, isNew: true);
    } catch (err) {
      // Rethrown so the Add Employee form stays open with the server message.
      employees.remove(e);
      notifyListeners();
      throw err is RepoWriteException ? err : RepoWriteException('Could not add the employee. Please try again.');
    }
    _audit('Added employee', '$name ($designation)', Icons.person_add_alt_outlined);
    notifyListeners();
    return e;
  }

  Future<bool> toggleEmployeeActive(Employee e) async {
    e.active = !e.active;
    notifyListeners();
    if (!await _persist(() => _repo.saveEmployee(e), undo: () => e.active = !e.active)) return false;
    _audit(e.active ? 'Activated employee' : 'Deactivated employee', e.name,
        e.active ? Icons.person_outline : Icons.person_off_outlined);
    notifyListeners();
    return true;
  }

  // ------------------------------------------------------- organisation setup

  void addDepartment(String name, String head, String description) {
    final d = Department(id: _newId('D'), name: name, head: head, description: description);
    departments.add(d);
    final log = _audit('Created department', name, Icons.account_tree_outlined);
    unawaited(_persist(() => _repo.saveDepartment(d, isNew: true), undo: () {
      departments.remove(d);
      auditLogs.remove(log);
    }));
    notifyListeners();
  }

  /// Sets (or clears, with nulls) a branch's office location / geofence.
  Future<bool> setBranchLocation(Branch b, {double? latitude, double? longitude, int? radiusMeters}) async {
    final (oLat, oLng, oRadius) = (b.latitude, b.longitude, b.geofenceRadiusMeters);
    b
      ..latitude = latitude
      ..longitude = longitude
      ..geofenceRadiusMeters = radiusMeters;
    notifyListeners();
    final ok = await _persist(() => _repo.saveBranch(b), undo: () {
      b
        ..latitude = oLat
        ..longitude = oLng
        ..geofenceRadiusMeters = oRadius;
    });
    if (ok) {
      _audit(latitude == null ? 'Removed branch geofence' : 'Set branch geofence', b.name, Icons.location_on_outlined);
      notifyListeners();
    }
    return ok;
  }

  // ------------------------------------------------------ company settings

  /// Loads organisation settings (Super Admin). Throws [RepoWriteException]
  /// with a user-facing message when they can't be read.
  Future<Map<String, String>> loadCompanySettings() => _repo.loadCompanySettings();

  Future<bool> saveCompanySettings(Map<String, Object?> settings) async {
    final ok = await _persist(() => _repo.saveCompanySettings(settings));
    if (ok) {
      _audit('Updated organisation settings', '${settings.length} setting(s)', Icons.settings_outlined);
      notifyListeners();
    }
    return ok;
  }

  void addBranch({
    required String name,
    required String city,
    required String address,
    required String hours,
    double? latitude,
    double? longitude,
    int? radiusMeters,
  }) {
    final b = Branch(
      id: _newId('B'),
      name: name,
      city: city,
      address: address,
      workingHours: hours,
      latitude: latitude,
      longitude: longitude,
      geofenceRadiusMeters: radiusMeters,
    );
    branches.add(b);
    final log = _audit('Created branch', name, Icons.apartment);
    unawaited(_persist(() => _repo.saveBranch(b, isNew: true), undo: () {
      branches.remove(b);
      auditLogs.remove(log);
    }));
    notifyListeners();
  }

  void saveShift({
    Shift? existing,
    required String name,
    required int sh,
    required int sm,
    required int eh,
    required int em,
    required int grace,
  }) {
    if (existing != null) {
      final (oName, oSh, oSm, oEh, oEm, oGrace) =
          (existing.name, existing.startHour, existing.startMinute, existing.endHour, existing.endMinute, existing.graceMinutes);
      existing
        ..name = name
        ..startHour = sh
        ..startMinute = sm
        ..endHour = eh
        ..endMinute = em
        ..graceMinutes = grace;
      final log = _audit('Updated shift', name, Icons.schedule);
      unawaited(_persist(() => _repo.saveShift(existing), undo: () {
        existing
          ..name = oName
          ..startHour = oSh
          ..startMinute = oSm
          ..endHour = oEh
          ..endMinute = oEm
          ..graceMinutes = oGrace;
        auditLogs.remove(log);
      }));
    } else {
      final s = Shift(id: _newId('S'), name: name, startHour: sh, startMinute: sm, endHour: eh, endMinute: em, graceMinutes: grace);
      shifts.add(s);
      final log = _audit('Created shift', name, Icons.schedule);
      unawaited(_persist(() => _repo.saveShift(s, isNew: true), undo: () {
        shifts.remove(s);
        auditLogs.remove(log);
      }));
    }
    notifyListeners();
  }

  void addHoliday(String name, DateTime date, String type) {
    final h = Holiday(id: _newId('H'), date: date, name: name, type: type);
    holidays.add(h);
    holidays.sort((a, b) => a.date.compareTo(b.date));
    final log = _audit('Added holiday', '$name (${Fmt.date(date)})', Icons.event_outlined);
    unawaited(_persist(() => _repo.saveHoliday(h), undo: () {
      holidays.remove(h);
      auditLogs.remove(log);
    }));
    notifyListeners();
  }

  void removeHoliday(Holiday h) {
    holidays.removeWhere((x) => x.id == h.id);
    final log = _audit('Removed holiday', h.name, Icons.event_busy_outlined);
    unawaited(_persist(() => _repo.deleteHoliday(h), undo: () {
      holidays
        ..add(h)
        ..sort((a, b) => a.date.compareTo(b.date));
      auditLogs.remove(log);
    }));
    notifyListeners();
  }

  // ----------------------------------------------------------- announcements

  List<Announcement> get publishedAnnouncements {
    final l = announcements.where((a) => a.published).toList();
    l.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.date.compareTo(a.date);
    });
    return l;
  }

  void saveAnnouncement({
    Announcement? existing,
    required String title,
    required String body,
    required String category,
    required String audience,
    required bool publish,
  }) {
    if (existing != null) {
      final (oTitle, oBody, oCategory, oAudience, oPublished) =
          (existing.title, existing.body, existing.category, existing.audience, existing.published);
      existing
        ..title = title
        ..body = body
        ..category = category
        ..audience = audience
        ..published = publish;
      final log = _audit('Edited announcement', title, Icons.edit_outlined);
      unawaited(_persist(() => _repo.saveAnnouncement(existing), undo: () {
        existing
          ..title = oTitle
          ..body = oBody
          ..category = oCategory
          ..audience = oAudience
          ..published = oPublished;
        auditLogs.remove(log);
      }));
    } else {
      final a = Announcement(
        id: _newId('AN'),
        title: title,
        body: body,
        category: category,
        date: DateTime.now(),
        author: me.name,
        audience: audience,
        published: publish,
      );
      announcements.add(a);
      final log = _audit(publish ? 'Published announcement' : 'Saved announcement draft', title, Icons.campaign_outlined);
      unawaited(_persist(() => _repo.saveAnnouncement(a, isNew: true), undo: () {
        announcements.remove(a);
        auditLogs.remove(log);
      }));
    }
    notifyListeners();
  }

  void togglePublish(Announcement a) {
    a.published = !a.published;
    final log = _audit(a.published ? 'Published announcement' : 'Unpublished announcement', a.title, Icons.campaign_outlined);
    if (a.published) {
      unawaited(_persist(() => _repo.publishAnnouncement(a), undo: () {
        a.published = false;
        auditLogs.remove(log);
      }));
    }
    notifyListeners();
  }

  void deleteAnnouncement(Announcement a) {
    announcements.removeWhere((x) => x.id == a.id);
    _audit('Deleted announcement', a.title, Icons.delete_outline);
    notifyListeners();
  }

  // ------------------------------------------------------------ notifications

  int get unreadCount => notifications.where((n) => !n.read).length;

  void markRead(AppNotification n) {
    if (n.read) return;
    n.read = true;
    unawaited(_persist(() => _repo.markNotificationRead(n), undo: () => n.read = false));
    notifyListeners();
  }

  void markAllRead() {
    final unread = notifications.where((n) => !n.read).toList();
    for (final n in unread) {
      n.read = true;
    }
    unawaited(_persist(() => _repo.markAllNotificationsRead(), undo: () {
      for (final n in unread) {
        n.read = false;
      }
    }));
    notifyListeners();
  }

  /// A record of the user's own action ("Leave request submitted"). Shown
  /// as read, like the copy the server keeps in the history, so it stays in
  /// the list after a refresh without raising the unread badge.
  void _addNotification(String title, String body, String type) {
    notifications.insert(
        0, AppNotification(id: _newId('N'), title: title, body: body, time: DateTime.now(), type: type, read: true));
  }

  // --------------------------------------------------------------- documents

  /// Uploads a file to the server; it appears in the list once stored.
  /// Throws [RepoWriteException] with a message safe to show.
  Future<DocumentItem> uploadDocument({
    required String title,
    required String category,
    required String filename,
    required List<int> bytes,
  }) async {
    final d = await _repo.uploadDocument(title: title, category: category, filename: filename, bytes: bytes);
    documents.insert(0, d);
    _audit('Uploaded document', title, Icons.upload_file_outlined);
    notifyListeners();
    return d;
  }

  /// Rebuilds listeners after a model object was edited in place.
  void refreshUi() => notifyListeners();

  /// Downloads [d] to [savePath]. Throws [RepoWriteException] on failure.
  Future<void> downloadDocument(DocumentItem d, String savePath) => _repo.downloadDocument(d, savePath);

  void deleteDocument(DocumentItem d) {
    final index = documents.indexWhere((x) => x.id == d.id);
    documents.removeWhere((x) => x.id == d.id);
    final log = _audit('Deleted document', d.title, Icons.delete_outline);
    unawaited(_persist(() => _repo.deleteDocument(d), undo: () {
      documents.insert(index < 0 ? 0 : index.clamp(0, documents.length), d);
      auditLogs.remove(log);
    }));
    notifyListeners();
  }

  // ---------------------------------------------------------------- expenses

  List<Expense> expensesFor(String empId) {
    final l = expenses.where((e) => e.employeeId == empId).toList();
    l.sort((a, b) => b.date.compareTo(a.date));
    return l;
  }

  void submitExpense({
    required String title,
    required String category,
    required double amount,
    required DateTime date,
    required bool receipt,
    required String notes,
  }) {
    final e = Expense(
      id: _newId('X'),
      employeeId: _meId,
      title: title,
      category: category,
      amount: amount,
      date: date,
      hasReceipt: receipt,
      notes: notes,
    );
    expenses.add(e);
    unawaited(_persist(() => _repo.saveExpense(e, isNew: true), undo: () => expenses.remove(e)).then((ok) {
      if (!ok) return;
      _addNotification('Expense claim submitted', '$title - ${Fmt.money(amount)} is pending approval.', 'system');
      notifyListeners();
    }));
    notifyListeners();
  }

  void reviewExpense(Expense e, String status) {
    final prev = e.status;
    e.status = status;
    final log = _audit('$status expense claim', '${nameOf(e.employeeId)} - ${e.title}',
        status == 'Rejected' ? Icons.cancel_outlined : Icons.check_circle_outline);
    unawaited(_persist(() => _repo.saveExpense(e), undo: () {
      e.status = prev;
      auditLogs.remove(log);
    }));
    notifyListeners();
  }

  // ------------------------------------------------------------------ assets

  List<Asset> assetsFor(String empId) => assets.where((a) => a.assignedTo == empId).toList();

  /// Registers an asset, with an optional photo. Returns false (and removes
  /// it again) when the server rejected it; the error has been reported.
  Future<bool> addAsset({
    required String name,
    required String type,
    required String serial,
    Uint8List? imageBytes,
    String? imageName,
  }) async {
    final a = Asset(
      id: _newId('AS'),
      name: name,
      type: type,
      serial: serial,
      hasImage: imageBytes != null,
      imageBytes: imageBytes,
      imageName: imageName,
    );
    assets.add(a);
    final log = _audit('Added asset', '$name ($serial)', Icons.inventory_2_outlined);
    notifyListeners();
    final ok = await _persist(() => _repo.saveAsset(a, isNew: true), undo: () {
      assets.remove(a);
      auditLogs.remove(log);
    });
    if (ok) notifyListeners();
    return ok;
  }

  final Map<String, Future<Uint8List?>> _assetImages = {};

  /// The asset's photo: the one picked on this device, else fetched once from
  /// the server and cached. Null when there is none or it couldn't be loaded.
  Future<Uint8List?> assetImage(Asset a) {
    final local = a.imageBytes;
    if (local != null) return Future.value(local);
    if (!a.hasImage) return Future.value(null);
    return _assetImages[a.id] ??= _repo.loadAssetImage(a).catchError((Object e) {
      debugPrint('assetImage failed: $e');
      _assetImages.remove(a.id); // retry on a later build
      return null;
    });
  }

  void assignAsset(Asset a, String? empId) {
    final (oTo, oStatus, oOn) = (a.assignedTo, a.status, a.assignedOn);
    a.assignedTo = empId;
    a.status = empId == null ? 'Available' : 'Assigned';
    a.assignedOn = empId == null ? null : DateTime.now();
    final log = _audit(empId == null ? 'Unassigned asset' : 'Assigned asset',
        empId == null ? a.name : '${a.name} to ${nameOf(empId)}', Icons.laptop_mac);
    unawaited(_persist(() => _repo.assignAsset(a, empId), undo: () {
      a
        ..assignedTo = oTo
        ..status = oStatus
        ..assignedOn = oOn;
      auditLogs.remove(log);
    }));
    notifyListeners();
  }

  void setAssetStatus(Asset a, String status) {
    final (oTo, oStatus) = (a.assignedTo, a.status);
    a.status = status;
    if (status != 'Assigned') a.assignedTo = null;
    final log = _audit('Updated asset status', '${a.name} - $status', Icons.build_outlined);
    unawaited(_persist(() => _repo.saveAsset(a), undo: () {
      a
        ..assignedTo = oTo
        ..status = oStatus;
      auditLogs.remove(log);
    }));
    notifyListeners();
  }

  // ----------------------------------------------------------------- tickets

  List<Ticket> ticketsFor(String empId) {
    final l = tickets.where((t) => t.employeeId == empId).toList();
    l.sort((a, b) => b.created.compareTo(a.created));
    return l;
  }

  void createTicket({required String subject, required String category, required String priority, required String message}) {
    final t = Ticket(
      id: 'T-${1043 + tickets.length}',
      employeeId: _meId,
      subject: subject,
      category: category,
      priority: priority,
      created: DateTime.now(),
    );
    t.messages.add(TicketMessage(fromMe: true, sender: me.name, text: message, time: DateTime.now()));
    tickets.add(t);
    unawaited(_persist(() => _repo.saveTicket(t, isNew: true), undo: () => tickets.remove(t)));
    notifyListeners();
  }

  /// Who a ticket category goes to. Mirrors the backend's `Ticket::audienceFor`:
  /// "Manager" -> the raiser's manager, "Super Admin" -> Super Admin, anything
  /// else -> HR (and Super Admin).
  static String ticketAudienceOf(String category) {
    final c = category.trim().toLowerCase();
    if (c.contains('manager')) return 'manager';
    if (c.contains('super') || c == 'admin') return 'super_admin';
    return 'hr';
  }

  /// Short "goes to" label for the create-ticket form and ticket cards.
  String ticketHandlerLabel(String category, {String? employeeId}) => switch (ticketAudienceOf(category)) {
        'manager' => () {
            final mgr = employeeById(employeeById(employeeId ?? _meId)?.managerId ?? '');
            return mgr == null ? 'Your reporting manager' : '${mgr.name} (manager)';
          }(),
        'super_admin' => 'Super Admin',
        _ => 'HR team',
      };

  /// Tickets other people raised that I handle. The API already returns only
  /// the tickets routed to this user; in demo mode apply the same routing.
  List<Ticket> get ticketInbox {
    final r = _role;
    final l = tickets.where((t) {
      if (t.employeeId == _meId) return false;
      if (_repo is! MockAppRepository) return true;
      final audience = ticketAudienceOf(t.category);
      if (r == UserRole.manager) {
        return audience == 'manager' && employeeById(t.employeeId)?.managerId == _meId;
      }
      return r == UserRole.hr;
    }).toList();
    l.sort((a, b) {
      // Tickets still waiting on support first, then newest.
      final rank = (a.isDone ? 1 : 0).compareTo(b.isDone ? 1 : 0);
      return rank != 0 ? rank : b.created.compareTo(a.created);
    });
    return l;
  }

  String ticketRaiserName(Ticket t) => t.employeeName ?? employeeById(t.employeeId)?.name ?? 'Employee';

  void setTicketStatus(Ticket t, String status) {
    final old = t.status;
    if (old == status) return;
    t.status = status;
    unawaited(_persist(() => _repo.setTicketStatus(t, status), undo: () => t.status = old));
    notifyListeners();
  }

  void replyTicket(Ticket t, String text) {
    final msg = TicketMessage(fromMe: true, sender: me.name, text: text, time: DateTime.now());
    t.messages.add(msg);
    // Same automatic moves as the API: support answering a new ticket, or the
    // employee answering a question support asked.
    final old = t.status;
    final mine = t.employeeId == _meId;
    if (!mine && old == 'Open') t.status = 'In Progress';
    if (mine && old == 'Waiting on you') t.status = 'In Progress';
    unawaited(_persist(() => _repo.replyTicket(t, text), undo: () {
      t.messages.remove(msg);
      t.status = old;
    }));
    notifyListeners();
    // Simulated support agent reply (demo mode only, on my own tickets).
    if (_repo is! MockAppRepository || !mine) return;
    Future<void>.delayed(const Duration(seconds: 2), () {
      t.messages.add(TicketMessage(
        fromMe: false,
        sender: 'Support Team',
        text: 'Thanks for the update. We are looking into this and will get back to you shortly.',
        time: DateTime.now(),
      ));
      notifyListeners();
    });
  }

  // ---------------------------------------------------------------- calendar

  List<CalendarEntry> calendarEntries() {
    final list = <CalendarEntry>[];
    for (final h in holidays) {
      list.add(CalendarEntry(date: dateOnly(h.date), title: h.name, type: 'Holiday', color: const Color(0xFF1F6F66), subtitle: h.type));
    }
    for (final m in meetings.where((m) => m.participantIds.contains(_meId))) {
      list.add(CalendarEntry(
          date: dateOnly(m.start),
          title: m.title,
          type: 'Meeting',
          color: const Color(0xFF175CD3),
          subtitle: '${Fmt.time(m.start)} - ${Fmt.time(m.end)}'));
    }
    for (final l in leaves.where((l) => l.employeeId == _meId && l.status != RequestStatus.rejected)) {
      var d = dateOnly(l.from);
      while (!d.isAfter(dateOnly(l.to))) {
        if (d.weekday < 6) {
          list.add(CalendarEntry(
              date: d,
              title: l.type,
              type: 'Leave',
              color: const Color(0xFF6941C6),
              subtitle: l.status.name == 'pending' ? 'Pending approval' : 'Approved'));
        }
        d = DateTime(d.year, d.month, d.day + 1);
      }
    }
    for (final w in wfhRequests.where((w) => w.employeeId == _meId && w.status != RequestStatus.rejected)) {
      var d = dateOnly(w.from);
      while (!d.isAfter(dateOnly(w.to))) {
        if (d.weekday < 6) {
          list.add(CalendarEntry(
              date: d,
              title: 'Work from home',
              type: 'WFH',
              color: const Color(0xFFB54708),
              subtitle: w.status == RequestStatus.pending ? 'Pending approval' : 'Approved'));
        }
        d = DateTime(d.year, d.month, d.day + 1);
      }
    }
    for (final a in announcements.where((a) => a.published && a.category == 'Event')) {
      list.add(CalendarEntry(date: dateOnly(a.date), title: a.title, type: 'Event', color: const Color(0xFFC11574)));
    }
    return list;
  }

  List<Meeting> get upcomingMeetings {
    final now = DateTime.now();
    final l = meetings.where((m) => m.participantIds.contains(_meId) && m.end.isAfter(now)).toList();
    l.sort((a, b) => a.start.compareTo(b.start));
    return l;
  }

  // ------------------------------------------------------------------- audit

  AuditLog _audit(String action, String target, IconData icon) {
    final log = AuditLog(id: _newId('AU'), time: DateTime.now(), actor: me.name, action: action, target: target, icon: icon);
    auditLogs.insert(0, log);
    return log;
  }
}
