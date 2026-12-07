// api_app_repository.dart
//
// Live implementation of [AppRepository] backed by the Laravel API
// (see FLUTTER_API_GUIDE.md). Selected at build time via
// `--dart-define=USE_API=true` (see api_config.dart).
//
// Design notes
// ─────────────
// * The contract was designed for a UI that keeps local copies of everything
//   and calls "save" hooks after mutating them. This adapter therefore does
//   *state-diffing*: it remembers which server ids / statuses / attendance
//   phases it last synced and translates each local mutation into the matching
//   endpoint call (check-in vs break vs check-out, submit vs approve vs reject).
// * All list endpoints are fetched in parallel in [load]. Role-scoped
//   endpoints (assets, audit log) are guarded so a 403 just yields an empty
//   list for non-admin users.
// * Write hooks are best-effort: ApiException is caught, the message is stored
//   in [lastError] and logged — the UI stays responsive and shows the change
//   locally until the next refresh.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/models.dart';
import '../../repositories/app_repository.dart';
import 'api_mappers.dart';
import 'office_api_client.dart' hide Json;

class ApiAppRepository implements AppRepository {
  ApiAppRepository(this._api);

  final OfficeApi _api;

  /// Last write-side error message, for diagnostics.
  @override
  String? lastError;

  // ----------------------------------------------------------- lookup caches
  final Map<String, int> _deptIds = {};
  final Map<String, int> _desigIds = {};
  final Map<String, int> _branchIds = {};
  final Map<String, int> _shiftIds = {};
  final Map<String, int> _leaveTypeIds = {};

  /// Leave type name -> "Max days / year" (0 = no limit).
  final Map<String, double> _leaveTypeMax = {};
  final Map<String, int> _expenseCatIds = {};
  final Map<String, int> _ticketCatIds = {};
  List<LeaveBalance> _balances = const [];

  // -------------------------------------- local id -> server id for new items
  final Map<String, int> _newStaffIds = {};
  final Map<String, int> _newDeptIds = {};
  final Map<String, int> _newBranchIds = {};
  final Map<String, int> _newShiftIds = {};
  final Map<String, int> _attIds = {};
  final Map<String, int> _leaveIds = {};
  final Map<String, int> _wfhIds = {};
  final Map<String, int> _regIds = {};
  final Map<String, int> _annIds = {};
  final Map<String, int> _expenseIds = {};
  final Map<String, int> _assetIds = {};
  final Map<String, int> _ticketIds = {};
  final Map<String, int> _holidayIds = {};

  // ------------------------------------------------------- state for diffing
  final Map<String, String> _attPhase = {}; // none | in | break | out
  final Map<String, RequestStatus> _leaveStatus = {};
  final Map<String, RequestStatus> _wfhStatus = {};
  final Map<String, RequestStatus> _regStatus = {};
  final Map<String, String> _expenseStatus = {};

  // ─────────────────────────────────────────────────────────────────────────
  // Helpers
  // ─────────────────────────────────────────────────────────────────────────

  int? get _myStaffId => _api.currentUser?.staffId;

  /// This year and next, so holidays added ahead (e.g. next year's list
  /// published in December) show in the calendar too.
  Future<List<Json>> _holidayRows(DateTime now) =>
      Future.wait([_api.holidays(year: now.year), _api.holidays(year: now.year + 1)])
          .then((years) => [...years[0], ...years[1]]);

  @override
  Future<List<Holiday>?> loadHolidays() async {
    try {
      return [for (final j in await _holidayRows(DateTime.now())) holidayFromJson(j)];
    } catch (e) {
      debugPrint('ApiAppRepository.loadHolidays: $e');
      return null; // keep what is on screen
    }
  }

  @override
  Future<({List<LeaveRequest> leaves, List<WFHRequest> wfh, List<RegularizationRequest> regularizations})?> loadRequests() async {
    try {
      final rows = await Future.wait([
        _allPages((p) => _api.listLeaveRequests(page: p, perPage: 100), pageSize: 100),
        _allPages((p) => _api.listWfh(page: p)),
        _allPages((p) => _api.listCorrections(page: p)),
      ]);
      return (
        leaves: [for (final j in rows[0]) leaveFromJson(j)],
        wfh: [for (final j in rows[1]) wfhFromJson(j)],
        regularizations: [for (final j in rows[2]) correctionFromJson(j)],
      );
    } catch (e) {
      debugPrint('ApiAppRepository.loadRequests: $e');
      return null; // keep what is on screen
    }
  }

  /// Last notification list fetched successfully, and whose it is (see
  /// load()); never shown to a different account.
  ({Object? user, List<Json> rows})? _lastNotifications;

  Future<T> _guard<T>(Future<T> f, T fallback) async {
    try {
      return await f;
    } on ApiException catch (e) {
      debugPrint('ApiAppRepository: $e');
      return fallback;
    } catch (e) {
      debugPrint('ApiAppRepository: $e');
      return fallback;
    }
  }

  /// Runs a write call. Failures are logged, stored in [lastError] and
  /// rethrown as [RepoWriteException] so the controller can roll back.
  Future<T> _run<T>(String label, Future<T> Function() call) async {
    lastError = null;
    try {
      return await call();
    } on ApiException catch (e) {
      lastError = e.message;
      debugPrint('ApiAppRepository.$label failed: $e');
      throw RepoWriteException(e.message);
    } catch (e) {
      lastError = 'Something went wrong while saving. Please try again.';
      debugPrint('ApiAppRepository.$label failed: $e');
      throw RepoWriteException(lastError!);
    }
  }

  /// Collects up to [maxPages] pages from a paginated endpoint.
  Future<List<Json>> _allPages(
    Future<PagedResult> Function(int page) fetch, {
    int maxPages = 4,
    int pageSize = 20,
  }) async {
    final first = await fetch(1);
    final out = <Json>[...first.items];
    if (!first.hasMore(pageSize: pageSize)) return out;
    final last = first.lastPage;
    if (last != null) {
      // Page count is known: fetch the rest at once, not one after another.
      final rest = await Future.wait([
        for (var p = 2; p <= last && p <= maxPages; p++) fetch(p),
      ]);
      for (final page in rest) {
        out.addAll(page.items);
      }
      return out;
    }
    for (var p = 2; p <= maxPages; p++) {
      final page = await fetch(p);
      out.addAll(page.items);
      if (!page.hasMore(pageSize: pageSize)) break;
    }
    return out;
  }

  int? _idOf(Map<String, int> created, String localId) =>
      created[localId] ?? int.tryParse(localId);

  // ─────────────────────────────────────────────────────────────────────────
  // Session / snapshot
  // ─────────────────────────────────────────────────────────────────────────

  @override
  String userIdFor(UserRole role) => _myStaffId?.toString() ?? 'me';

  @override
  List<String> get leaveTypeNames => _leaveTypeIds.keys.toList();

  @override
  List<String> get expenseCategoryNames => _expenseCatIds.keys.toList();

  @override
  List<String> get ticketCategoryNames => _ticketCatIds.keys.toList();

  @override
  void clearCache() => _api.clearCache();

  @override
  Future<AppSnapshot> load() async {
    final me = _api.currentUser;
    final myId = _myStaffId;
    final now = DateTime.now();

    // Lookups (needed to resolve names -> ids when mapping) and the main data
    // batch are fetched at the same time: one network round trip, not two.
    final lookupsFuture = Future.wait([
      _guard(_api.departments(), const <Json>[]),
      _guard(_api.designations(), const <Json>[]),
      _guard(_api.branches(), const <Json>[]),
      _guard(_api.teams(), const <Json>[]),
      _guard(_api.shifts(), const <Json>[]),
      _guard(_api.leaveTypes(), const <Json>[]),
      _guard(_api.expenseCategories(), const <Json>[]),
      _guard(_api.ticketCategories(), const <Json>[]),
    ]);

    // Today's record, plus the requests that depend on it (its breaks, and my
    // shift assignment when today has no shift). Chained here so they run
    // alongside the main batch instead of as extra round trips after it.
    final todayFuture = _guard(
      myId == null ? Future.value(const <String, dynamic>{}) : _api.attendanceToday(),
      const <String, dynamic>{},
    );
    final breaksFuture = todayFuture.then((today) {
      final serverId = intOrNull(asMap(today['attendance'])?['id']);
      return serverId == null ? Future.value(const <Json>[]) : _guard(_api.listBreaks(serverId), const <Json>[]);
    });
    final assignmentsFuture = todayFuture.then((today) {
      final hasShift = str(asMap(today['shift'])?['name']).isNotEmpty;
      return hasShift || myId == null
          ? Future.value(const <Json>[])
          : _guard(_api.staffShiftAssignments(myId), const <Json>[]);
    });

    // ── main data batch ──
    final batchFuture = Future.wait([
      _guard(_allPages((p) => _api.listStaff(page: p, perPage: 100), pageSize: 100), const <Json>[]),
      _guard(_holidayRows(now), const <Json>[]),
      _guard(
        _allPages(
          (p) => _api.listAttendance(
              page: p,
              perPage: 100,
              from: ymd(DateTime(now.year, now.month - 3, now.day)),
              to: ymd(now)),
          pageSize: 100,
        ),
        const <Json>[],
      ),
      todayFuture,
      _guard(_allPages((p) => _api.listLeaveRequests(page: p, perPage: 100), pageSize: 100), const <Json>[]),
      _guard(_allPages((p) => _api.listWfh(page: p)), const <Json>[]),
      _guard(_allPages((p) => _api.listCorrections(page: p)), const <Json>[]),
      _guard(_allPages((p) => _api.listAnnouncements(page: p)), const <Json>[]),
      // The whole history (up to 200), read ones included. If the request
      // fails, keep the last list rather than showing it empty.
      _allPages((p) => _api.listNotifications(page: p), maxPages: 10).then((rows) {
        _lastNotifications = (user: me?.id, rows: rows);
        return rows;
      }).catchError((Object e) {
        debugPrint('ApiAppRepository: notifications: $e');
        final last = _lastNotifications;
        return last != null && last.user == me?.id ? last.rows : const <Json>[];
      }),
      _guard(_allPages((p) => _api.listDocuments(page: p)), const <Json>[]),
      _guard(_allPages((p) => _api.listExpenses(page: p)), const <Json>[]),
      _guard(_allPages((p) => _api.listMeetings(page: p)), const <Json>[]),
      _guard(_allPages((p) => _api.listTickets(page: p)), const <Json>[]),
      _guard(
        me?.isAdmin == true
            ? _api.auditLogs(page: 1)
            : Future.value(PagedResult(items: const [], currentPage: 1)),
        PagedResult(items: const [], currentPage: 1),
      ),
      _guard(_api.leaveBalances(year: now.year), const <Json>[]),
      _guard(
        _managesAssets(me) ? _allPages((p) => _api.listAssets(page: p)) : Future.value(const <Json>[]),
        const <Json>[],
      ),
      _guard(myId == null ? Future.value(const <Json>[]) : _api.staffAssets(myId), const <Json>[]),
      _guard<Json?>(myId == null ? Future.value(null) : _api.wfhBalance(year: now.year), null),
    ]);

    final lookups = await lookupsFuture;
    final batch = await batchFuture;

    final deptRows = lookups[0];
    final desigRows = lookups[1];
    final branchRows = lookups[2];
    final shiftRows = lookups[4];
    final leaveTypeRows = lookups[5];
    final expenseCatRows = lookups[6];
    final ticketCatRows = lookups[7];

    for (final j in deptRows) {
      _deptIds[str(j['name'])] = intOrNull(j['id']) ?? -1;
    }
    for (final j in desigRows) {
      _desigIds[str(j['title'])] = intOrNull(j['id']) ?? -1;
    }
    for (final j in branchRows) {
      _branchIds[str(j['name'])] = intOrNull(j['id']) ?? -1;
    }
    for (final j in shiftRows) {
      _shiftIds[str(j['name'])] = intOrNull(j['id']) ?? -1;
    }
    _leaveTypeMax.clear();
    for (final j in leaveTypeRows) {
      _leaveTypeIds[str(j['name'])] = intOrNull(j['id']) ?? -1;
      _leaveTypeMax[str(j['name'])] = numOrZero(j['max_days']);
    }
    for (final j in expenseCatRows) {
      _expenseCatIds[str(j['name'])] = intOrNull(j['id']) ?? -1;
    }
    for (final j in ticketCatRows) {
      _ticketCatIds[str(j['name'])] = intOrNull(j['id']) ?? -1;
    }

    final staffRows = batch[0] as List<Json>;
    final holidayRows = batch[1] as List<Json>;
    final attRows = batch[2] as List<Json>;
    final today = batch[3] as Json;
    final leaveRows = batch[4] as List<Json>;
    final wfhRows = batch[5] as List<Json>;
    final correctionRows = batch[6] as List<Json>;
    final annRows = batch[7] as List<Json>;
    final notifRows = batch[8] as List<Json>;
    final docRows = batch[9] as List<Json>;
    final expenseRows = batch[10] as List<Json>;
    final meetingRows = batch[11] as List<Json>;
    final ticketRows = batch[12] as List<Json>;
    final auditPage = batch[13] as PagedResult;
    final balanceRows = batch[14] as List<Json>;
    final assetRows = batch[15] as List<Json>;
    final myAssetRows = batch[16] as List<Json>;
    final wfhBalanceRow = batch[17] as Json?;

    // ── my shift name (from today's shift or my open shift assignment) ──
    String myShift = str(asMap(today['shift'])?['name']);
    if (myShift.isEmpty && myId != null) {
      final assignments = await assignmentsFuture;
      for (final a in assignments) {
        if (a['effective_to'] == null) {
          myShift = str(asMap(a['shift'])?['name']);
          if (myShift.isEmpty) {
            final sid = intOrNull(a['shift_id']);
            for (final e in _shiftIds.entries) {
              if (e.value == sid) myShift = e.key;
            }
          }
          break;
        }
      }
    }

    // ── employees ──
    final myRole = _roleFor(me);
    final employees = <Employee>[
      for (final j in staffRows)
        employeeFromStaff(
          j,
          role: intOrNull(j['id']) == myId ? myRole : UserRole.employee,
          shiftName: intOrNull(j['id']) == myId ? myShift : '',
        ),
    ];
    if (myId != null && !employees.any((e) => e.id == '$myId')) {
      final mine = await _guard(
        _api.getStaff(myId).then((s) => s.raw),
        const <String, dynamic>{},
      );
      if (mine.isNotEmpty) {
        employees.add(employeeFromStaff(mine, role: myRole, shiftName: myShift));
      }
    }
    if (employees.isEmpty || (myId == null && me != null)) {
      // Account without a staff profile — synthesise one so the UI is stable.
      employees.removeWhere((e) => e.id == 'me');
      employees.add(Employee(
        id: 'me',
        name: me?.name ?? 'User',
        email: me?.email ?? '',
        phone: '',
        department: '',
        designation: '',
        branch: '',
        shift: myShift,
        joinDate: DateTime.now(),
        role: myRole,
      ));
    }

    final branchOf = {for (final e in employees) e.id: e.branch};

    // ── attendance (+ today's record merged with breaks) ──
    final attendance = <Attendance>[
      for (final j in attRows)
        attendanceFromJson(j, office: branchOf[str(j['staff_id'])] ?? 'Office'),
    ];
    final todayAtt = asMap(today['attendance']);
    if (todayAtt != null && todayAtt['id'] != null) {
      final breaks = <AttendanceBreak>[
        for (final b in await breaksFuture) breakFromJson(b),
      ];
      final active = asMap(todayAtt['active_break']);
      if (active != null && breaks.every((b) => b.end != null)) {
        breaks.add(breakFromJson(active));
      }
      final merged = attendanceFromJson(
        todayAtt,
        breaks: breaks,
        office: myId == null ? 'Office' : (branchOf['$myId'] ?? 'Office'),
      );
      attendance.removeWhere((a) => a.id == merged.id);
      attendance.add(merged);
    }

    // ── map rows into domain models ──
    final leaves = [for (final j in leaveRows) leaveFromJson(j)];
    final wfh = [for (final j in wfhRows) wfhFromJson(j)];
    final regs = [for (final j in correctionRows) correctionFromJson(j)];
    final expenses = [for (final j in expenseRows) expenseFromJson(j)];
    final assets = _managesAssets(me)
        ? [for (final j in assetRows) assetFromJson(j)]
        : [for (final j in myAssetRows) staffAssetFromJson(j, userIdFor(myRole))];
    final tickets = [for (final j in ticketRows) ticketFromJson(j, currentUserId: me?.id.toString(), myStaffId: myId?.toString())];

    _balances = _balancesFrom(balanceRows);

    // Seed the diffing state so the first save does the right thing.
    for (final a in attendance) {
      _attPhase[a.id] = _phaseOf(a);
    }
    for (final r in leaves) {
      _leaveStatus[r.id] = r.status;
    }
    for (final r in wfh) {
      _wfhStatus[r.id] = r.status;
    }
    for (final r in regs) {
      _regStatus[r.id] = r.status;
    }
    for (final e in expenses) {
      _expenseStatus[e.id] = e.status;
    }
    for (final t in ticketRows) {
      _ticketIds[str(t['ticket_number'], str(t['id']))] = intOrNull(t['id']) ?? -1;
    }

    return AppSnapshot(
      employees: employees,
      departments: [for (final j in deptRows) departmentFromJson(j)],
      branches: [for (final j in branchRows) branchFromJson(j)],
      shifts: _mergeShifts([...shiftRows, asMap(today['shift']), for (final j in staffRows) asMap(j['shift'])]),
      holidays: [for (final j in holidayRows) holidayFromJson(j)],
      attendance: attendance,
      leaves: leaves,
      wfhRequests: wfh,
      regularizations: regs,
      announcements: [for (final j in annRows) announcementFromJson(j)],
      notifications: [for (final j in notifRows) notificationFromJson(j)],
      documents: [for (final j in docRows) documentFromJson(j)],
      payslips: const [], // no payslip endpoint in the API
      expenses: expenses,
      meetings: [for (final j in meetingRows) _meeting(j)],
      assets: assets,
      tickets: tickets,
      auditLogs: [for (final j in auditPage.items) auditFromJson(j)],
      leaveTypeNames: leaveTypeNames,
      leaveBalances: _balances,
      wfhBalance: wfhBalanceRow == null ? null : _wfhFrom(wfhBalanceRow),
    );
  }

  /// Shift rows from `/shifts` plus any embedded in today's record or staff
  /// rows, one per id. The embedded ones are read fresh (the `/shifts` list
  /// is cached server-side), so they win when both are present.
  List<Shift> _mergeShifts(List<Json?> rows) {
    final byId = <String, Shift>{};
    for (final j in rows) {
      if (j == null || str(j['id']).isEmpty || str(j['start_time']).isEmpty) continue;
      final s = shiftFromJson(j);
      byId[s.id] = s;
      _shiftIds[s.name] = intOrNull(j['id']) ?? -1;
    }
    return byId.values.toList();
  }

  @override
  Future<({List<Department> departments, List<Branch> branches, List<Shift> shifts})> loadOrgLookups() async {
    final rows = await Future.wait([_api.departments(), _api.branches(), _api.shifts()]);
    for (final j in rows[0]) {
      _deptIds[str(j['name'])] = intOrNull(j['id']) ?? -1;
    }
    for (final j in rows[1]) {
      _branchIds[str(j['name'])] = intOrNull(j['id']) ?? -1;
    }
    for (final j in rows[2]) {
      _shiftIds[str(j['name'])] = intOrNull(j['id']) ?? -1;
    }
    return (
      departments: [for (final j in rows[0]) departmentFromJson(j)],
      branches: [for (final j in rows[1]) branchFromJson(j)],
      shifts: [for (final j in rows[2]) shiftFromJson(j)],
    );
  }

  @override
  Future<List<Attendance>> loadAttendanceFor(String employeeId, DateTime from, DateTime to) async {
    final staffId = int.tryParse(employeeId);
    if (staffId == null) return const [];
    try {
      final rows = await _allPages(
        (p) => _api.listAttendance(staffId: staffId, from: ymd(from), to: ymd(to), page: p, perPage: 100),
        pageSize: 100,
      );
      final list = [for (final j in rows) attendanceFromJson(j)];
      for (final a in list) {
        _attPhase.putIfAbsent(a.id, () => _phaseOf(a));
      }
      return list;
    } on ApiException catch (e) {
      throw RepoWriteException(e.message);
    }
  }

  Meeting _meeting(Json j) {
    final m = meetingFromJson(j);
    if (m.organizerId.isNotEmpty && !m.participantIds.contains(m.organizerId)) {
      m.participantIds.add(m.organizerId);
    }
    return m;
  }

  /// Super Admin, HR Admin and Managers manage the company asset inventory.
  static bool _managesAssets(AppUser? u) => u != null && (u.isAdmin || u.isManager);

  UserRole _roleFor(AppUser? u) {
    if (u == null) return UserRole.employee;
    if (u.isAdmin) return UserRole.hr;
    if (u.isManager) return UserRole.manager;
    return UserRole.employee;
  }

  static String _phaseOf(Attendance a) {
    if (a.checkOut != null) return 'out';
    if (a.breaks.isNotEmpty && a.breaks.last.end == null) return 'break';
    if (a.checkIn != null) return 'in';
    return 'none';
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Employees
  // ─────────────────────────────────────────────────────────────────────────

  @override
  Future<void> saveEmployee(Employee e, {bool isNew = false}) => _run('saveEmployee', () async {
        var id = _idOf(_newStaffIds, e.id);
        if (isNew || id == null) {
          final parts = e.name.trim().split(RegExp(r'\s+'));
          final created = await _api.createStaff({
            'employee_code': 'EMP${DateTime.now().millisecondsSinceEpoch % 100000}',
            'first_name': parts.first,
            if (parts.length > 1) 'last_name': parts.sublist(1).join(' '),
            'email': e.email,
            if (e.phone.isNotEmpty) 'phone': e.phone,
            'department_id': _deptIds[e.department],
            'designation_id': _desigIds[e.designation] ?? await _ensureDesignation(e.designation),
            'branch_id': _branchIds[e.branch],
            'manager_id': int.tryParse(e.managerId ?? ''),
            'joining_date': ymd(e.joinDate),
            'employment_status': 'active',
            'create_login': true,
            'role': switch (e.role) {
              UserRole.hr => 'HR Admin',
              UserRole.manager => 'Manager',
              _ => 'Employee',
            },
          });
          id = created.id;
          _newStaffIds[e.id] = id;
          final sid = _shiftIds[e.shift];
          if (sid != null) {
            await _api.assignShift(id, shiftId: sid, effectiveFrom: ymd(e.joinDate));
          }
          return;
        }
        if (!e.active) {
          await _api.deactivateStaff(id);
          return;
        }
        final parts = e.name.trim().split(RegExp(r'\s+'));
        await _api.updateStaff(id, {
          'first_name': parts.first,
          if (parts.length > 1) 'last_name': parts.sublist(1).join(' '),
          'email': e.email,
          if (e.phone.isNotEmpty) 'phone': e.phone,
          'department_id': _deptIds[e.department],
          'branch_id': _branchIds[e.branch],
          'manager_id': int.tryParse(e.managerId ?? ''),
          'employment_status': 'active',
        });
      });

  Future<int?> _ensureDesignation(String title) async {
    if (title.isEmpty) return null;
    final created = await _api.createDesignation(title: title);
    final id = intOrNull(created['id']);
    if (id != null) _desigIds[title] = id;
    return id;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Attendance (check-in / breaks / check-out via phase diffing)
  // ─────────────────────────────────────────────────────────────────────────

  @override
  Future<void> saveAttendance(Attendance a) => _run('saveAttendance', () async {
        final prev = _attPhase[a.id] ?? 'none';
        final next = _phaseOf(a);
        var serverId = _idOf(_attIds, a.id);

        // A record that went straight to completed with a "Regularized" note
        // was applied server-side by approving the correction — do not punch.
        final appliedByCorrection = a.note == 'Regularized';

        if (!appliedByCorrection) {
          final loc = a.punchLocation;
          if (prev == 'none' && next == 'in') {
            final res = await _api.checkIn(
              latitude: loc?.latitude,
              longitude: loc?.longitude,
              accuracyMeters: loc?.accuracyMeters,
            );
            serverId = intOrNull(res['id']);
            if (serverId != null) _attIds[a.id] = serverId;
          } else if (serverId != null) {
            if (prev == 'in' && next == 'break') {
              await _api.startBreak(serverId);
            } else if (prev == 'break' && next == 'in') {
              await _api.endBreak(serverId);
            } else if (next == 'out') {
              if (prev == 'break') await _api.endBreak(serverId);
              await _api.checkOut(
                latitude: loc?.latitude,
                longitude: loc?.longitude,
                accuracyMeters: loc?.accuracyMeters,
              );
            }
          }
        }
        _attPhase[a.id] = next;
      });

  // ─────────────────────────────────────────────────────────────────────────
  // Leave / WFH / corrections (submit + approve/reject via status diffing)
  // ─────────────────────────────────────────────────────────────────────────

  @override
  Future<void> saveLeave(LeaveRequest r) => _run('saveLeave', () async {
        var sid = _idOf(_leaveIds, r.id);
        if (sid == null) {
          if (r.status != RequestStatus.pending) return;
          final typeId = _leaveTypeIds[r.type] ??
              (_leaveTypeIds.values.isEmpty ? null : _leaveTypeIds.values.first);
          if (typeId == null) return;
          final res = await _api.applyLeave(
            leaveTypeId: typeId,
            fromDate: ymd(r.from),
            toDate: ymd(r.to),
            partialDay: r.halfDay,
            reason: r.reason,
          );
          sid = intOrNull(res['id']);
          if (sid != null) _leaveIds[r.id] = sid;
          _leaveStatus[r.id] = RequestStatus.pending;
          return;
        }
        final prev = _leaveStatus[r.id] ?? RequestStatus.pending;
        if (r.status == prev) return;
        if (r.status == RequestStatus.approved) {
          await _api.approveLeave(sid);
        } else {
          await _api.rejectLeave(sid, comments: r.reviewerNote ?? 'Rejected');
        }
        _leaveStatus[r.id] = r.status;
      });

  @override
  Future<void> saveWfh(WFHRequest r) => _run('saveWfh', () async {
        var sid = _idOf(_wfhIds, r.id);
        if (sid == null) {
          if (r.status != RequestStatus.pending) return;
          final res =
              await _api.requestWfh(fromDate: ymd(r.from), toDate: ymd(r.to), reason: r.reason);
          sid = intOrNull(res['id']);
          if (sid != null) _wfhIds[r.id] = sid;
          _wfhStatus[r.id] = RequestStatus.pending;
          return;
        }
        final prev = _wfhStatus[r.id] ?? RequestStatus.pending;
        if (r.status == prev) return;
        if (r.status == RequestStatus.approved) {
          await _api.approveWfh(sid);
        } else {
          await _api.rejectWfh(sid, comment: 'Rejected');
        }
        _wfhStatus[r.id] = r.status;
      });

  // ── Leave / WFH added by HR for an employee ──

  @override
  Map<String, double> get leaveQuotas => {
        for (final e in _leaveTypeMax.entries)
          if (e.value > 0) e.key: e.value,
      };

  /// `/leave/balances` rows (one per leave type): the allowance HR set
  /// ("entitled", 0 when not set) and what is used / pending.
  static List<LeaveBalance> _balancesFrom(List<Json> rows) => [
        for (final j in rows)
          LeaveBalance(
            type: str(asMap(j['leave_type'])?['name'], 'Leave'),
            total: j.containsKey('entitled') ? numOrZero(j['entitled']) : numOrZero(j['opening']) + numOrZero(j['accrued']),
            used: numOrZero(j['used']),
            pending: numOrZero(j['pending']),
            limited: j['limited'] != false,
          ),
      ];

  /// `/wfh/balance` -> the yearly WFH allowance.
  static LeaveBalance _wfhFrom(Json j) => LeaveBalance(
        type: 'Work from home',
        total: numOrZero(j['allowed']),
        used: numOrZero(j['used']),
        pending: numOrZero(j['pending']),
      );

  static Allowances _allowancesFrom(Json j) => (
        leave: _balancesFrom([for (final r in asList(j['leave'])) r]),
        wfh: _wfhFrom(asMap(j['wfh']) ?? const {}),
      );

  @override
  Future<Allowances?> loadBalancesFor(String employeeId) async {
    final staffId = int.tryParse(employeeId);
    if (staffId == null) return null;
    final year = DateTime.now().year;
    try {
      final r = await Future.wait([
        _api.leaveBalances(year: year, staffId: staffId),
        _api.wfhBalance(year: year, staffId: staffId).then((j) => [j]),
      ]);
      return (leave: _balancesFrom(r[0]), wfh: _wfhFrom(r[1].first));
    } catch (e) {
      debugPrint('ApiAppRepository.loadBalancesFor: $e');
      return null;
    }
  }

  @override
  Future<Allowances?> saveAllowances(String employeeId, {required Map<String, double> leave, required double wfhDays}) =>
      _run('saveAllowances', () async {
        final res = await _api.setStaffAllowances(
          _staffIdOf(employeeId),
          year: DateTime.now().year,
          leave: {
            for (final e in leave.entries)
              if (_leaveTypeIds[e.key] != null) _leaveTypeIds[e.key]!: e.value,
          },
          wfhDays: wfhDays,
        );
        return _allowancesFrom(res);
      });

  @override
  Future<String> applyDefaultAllowances({double? wfhDays}) => _run('applyDefaultAllowances', () async {
        final res = await _api.applyDefaultAllowances(year: DateTime.now().year, wfhDays: wfhDays);
        return res.message;
      });

  int _staffIdOf(String employeeId) {
    final id = _idOf(_newStaffIds, employeeId);
    if (id == null) throw ApiException('This employee is not saved on the server yet.');
    return id;
  }

  @override
  Future<LeaveRequest> addLeaveFor(String employeeId,
          {required String type, required DateTime from, required DateTime to, bool halfDay = false, String reason = ''}) =>
      _run('addLeaveFor', () async {
        final typeId = _leaveTypeIds[type];
        if (typeId == null) throw ApiException('Unknown leave type "$type". Pull to refresh and try again.');
        final res = await _api.addStaffLeave(_staffIdOf(employeeId),
            leaveTypeId: typeId, fromDate: ymd(from), toDate: ymd(to), partialDay: halfDay, reason: reason);
        final r = leaveFromJson(res);
        _leaveStatus[r.id] = r.status;
        return r;
      });

  @override
  Future<WFHRequest> addWfhFor(String employeeId, {required DateTime from, required DateTime to, String reason = ''}) =>
      _run('addWfhFor', () async {
        final res = await _api.addStaffWfh(_staffIdOf(employeeId), fromDate: ymd(from), toDate: ymd(to), reason: reason);
        final r = wfhFromJson(res);
        _wfhStatus[r.id] = r.status;
        return r;
      });

  @override
  Future<void> cancelLeaveFor(LeaveRequest r) => _run('cancelLeaveFor', () async {
        final sid = _idOf(_leaveIds, r.id);
        if (sid == null) throw ApiException('This leave is not saved on the server yet.');
        await _api.cancelStaffLeave(_staffIdOf(r.employeeId), sid);
        _leaveStatus[r.id] = RequestStatus.rejected;
      });

  @override
  Future<WFHRequest> cancelWfhFor(WFHRequest r) => _run('cancelWfhFor', () async {
        final sid = _idOf(_wfhIds, r.id);
        if (sid == null) throw ApiException('This work from home is not saved on the server yet.');
        final updated = wfhFromJson(await _api.cancelStaffWfh(_staffIdOf(r.employeeId), sid));
        _wfhStatus[r.id] = updated.status;
        return updated;
      });

  @override
  Future<void> saveRegularization(RegularizationRequest r) =>
      _run('saveRegularization', () async {
        var sid = _idOf(_regIds, r.id);
        if (sid == null) {
          if (r.status != RequestStatus.pending) return;
          final res = await _api.createCorrection(
            workDate: ymd(r.date),
            reason: r.reason,
            checkInAt: r.requestedIn?.toUtc().toIso8601String(),
            checkOutAt: r.requestedOut?.toUtc().toIso8601String(),
          );
          sid = intOrNull(res['id']);
          if (sid != null) _regIds[r.id] = sid;
          _regStatus[r.id] = RequestStatus.pending;
          return;
        }
        final prev = _regStatus[r.id] ?? RequestStatus.pending;
        if (r.status == prev) return;
        if (r.status == RequestStatus.approved) {
          await _api.approveCorrection(sid);
        } else {
          await _api.rejectCorrection(sid, comment: 'Rejected');
        }
        _regStatus[r.id] = r.status;
      });

  // ─────────────────────────────────────────────────────────────────────────
  // Organisation setup
  // ─────────────────────────────────────────────────────────────────────────

  @override
  Future<void> saveDepartment(Department d, {bool isNew = false}) =>
      _run('saveDepartment', () async {
        final id = _idOf(_newDeptIds, d.id);
        if (isNew || id == null) {
          final res = await _api.createDepartment(
            name: d.name,
            code: d.description.isEmpty ? _code(d.name) : d.description,
            headStaffId: int.tryParse(d.head),
          );
          final newId = intOrNull(res['id']);
          if (newId != null) {
            _newDeptIds[d.id] = newId;
            _deptIds[d.name] = newId;
          }
        } else {
          await _api.updateDepartment(id, {
            'name': d.name,
            'head_staff_id': int.tryParse(d.head),
          });
        }
      });

  @override
  Future<void> saveBranch(Branch b, {bool isNew = false}) =>
      _run('saveBranch', () async {
        final id = _idOf(_newBranchIds, b.id);
        if (isNew || id == null) {
          final res = await _api.createBranch(
            name: b.name,
            code: _code(b.name),
            address: b.address.isEmpty ? b.city : b.address,
            timezone: _timezoneOf(b),
            status: 'active',
            latitude: b.latitude,
            longitude: b.longitude,
            geofenceRadiusMeters: b.geofenceRadiusMeters,
          );
          final newId = intOrNull(res['id']);
          if (newId != null) {
            _newBranchIds[b.id] = newId;
            _branchIds[b.name] = newId;
          }
        } else {
          await _api.updateBranch(id, {
            'name': b.name,
            'address': b.address.isEmpty ? b.city : b.address,
            if (_timezoneOf(b) != null) 'timezone': _timezoneOf(b),
            'latitude': b.latitude,
            'longitude': b.longitude,
            'geofence_radius_meters': b.geofenceRadiusMeters,
          });
        }
      });

  /// The API stores an IANA timezone where the app shows "working hours";
  /// only send the field when it actually holds a timezone (e.g. a branch
  /// loaded from the server), never free text like "09:30 AM - 06:30 PM".
  String? _timezoneOf(Branch b) {
    final v = b.workingHours.trim();
    return RegExp(r'^(UTC|[A-Za-z]+/[A-Za-z_\-+0-9/]+)$').hasMatch(v) ? v : null;
  }

  @override
  Future<void> saveShift(Shift s, {bool isNew = false}) =>
      _run('saveShift', () async {
        String hhmm(int h, int m) =>
            '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
        final id = _idOf(_newShiftIds, s.id);
        if (isNew || id == null) {
          final res = await _api.createShift(
            name: s.name,
            startTime: hhmm(s.startHour, s.startMinute),
            endTime: hhmm(s.endHour, s.endMinute),
            graceMinutes: s.graceMinutes,
          );
          final newId = intOrNull(res['id']);
          if (newId != null) {
            _newShiftIds[s.id] = newId;
            _shiftIds[s.name] = newId;
          }
        } else {
          await _api.updateShift(id, {
            'name': s.name,
            'start_time': hhmm(s.startHour, s.startMinute),
            'end_time': hhmm(s.endHour, s.endMinute),
            'grace_minutes': s.graceMinutes,
          });
        }
      });

  @override
  Future<void> saveHoliday(Holiday h) => _run('saveHoliday', () async {
        final res = await _api.createHoliday(
          holidayDate: ymd(h.date),
          name: h.name,
          type: h.type.toLowerCase(),
        );
        final newId = intOrNull(res['id']);
        if (newId != null) _holidayIds[h.id] = newId;
      });

  @override
  Future<void> deleteHoliday(Holiday h) => _run('deleteHoliday', () async {
        final id = _holidayIds[h.id] ?? int.tryParse(h.id);
        if (id != null) await _api.deleteHoliday(id);
      });

  String _code(String name) {
    final base = name.toUpperCase().replaceAll(RegExp(r'[^A-Z]'), '');
    final stem = base.length >= 3 ? base.substring(0, 3) : base.padRight(3, 'X');
    return '$stem${DateTime.now().millisecondsSinceEpoch % 1000}';
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Announcements & notifications
  // ─────────────────────────────────────────────────────────────────────────

  @override
  Future<void> saveAnnouncement(Announcement a, {bool isNew = false}) =>
      _run('saveAnnouncement', () async {
        final id = _idOf(_annIds, a.id);
        final audience = switch (a.audience.toLowerCase()) {
          'branch' => 'branch',
          'department' => 'department',
          _ => 'all',
        };
        if (isNew || id == null) {
          final res = await _api.createAnnouncement(
            title: a.title,
            body: a.body,
            audience: audience,
            publish: a.published,
          );
          final newId = intOrNull(res['id']);
          if (newId != null) _annIds[a.id] = newId;
        } else {
          await _api.updateAnnouncement(id, {'title': a.title, 'body': a.body});
        }
      });

  @override
  Future<void> publishAnnouncement(Announcement a) =>
      _run('publishAnnouncement', () async {
        final id = _idOf(_annIds, a.id);
        if (id != null) await _api.publishAnnouncement(id);
      });

  @override
  Future<void> markNotificationRead(AppNotification n) =>
      _run('markNotificationRead', () async {
        final id = int.tryParse(n.id);
        if (id != null) await _api.markNotificationRead(id);
      });

  @override
  Future<void> markAllNotificationsRead() =>
      _run('markAllNotificationsRead', () => _api.markAllNotificationsRead());

  // ─────────────────────────────────────────────────────────────────────────
  // Documents / expenses / assets / tickets
  // ─────────────────────────────────────────────────────────────────────────

  @override
  Future<void> deleteDocument(DocumentItem d) => _run('deleteDocument', () async {
        final id = int.tryParse(d.id);
        if (id != null) await _api.deleteDocument(id);
      });

  @override
  Future<DocumentItem> uploadDocument({required String title, required String category, required String filename, required List<int> bytes}) async {
    try {
      final res = await _api.uploadDocument(
        title: title,
        bytes: bytes,
        filename: filename,
        category: category,
        visibility: 'public', // company documents: every employee can see them
      );
      lastError = null;
      return documentFromJson(res);
    } on ApiException catch (e) {
      lastError = e.message;
      throw RepoWriteException(e.message);
    } catch (e) {
      lastError = 'Could not upload the document. Please try again.';
      throw RepoWriteException(lastError!);
    }
  }

  @override
  Future<void> downloadDocument(DocumentItem d, String savePath) async {
    final id = int.tryParse(d.id);
    if (id == null) throw RepoWriteException('This document is not on the server yet.');
    try {
      await _api.downloadDocument(id, savePath);
    } on ApiException catch (e) {
      throw RepoWriteException(e.message);
    }
  }

  @override
  Future<void> saveExpense(Expense e, {bool isNew = false}) =>
      _run('saveExpense', () async {
        var sid = _idOf(_expenseIds, e.id);
        if (sid == null) {
          final catId = _expenseCatIds[e.category] ??
              (_expenseCatIds.values.isEmpty ? null : _expenseCatIds.values.first);
          if (catId == null) return;
          final res = await _api.createExpense(
            categoryId: catId,
            amount: e.amount,
            expenseDate: ymd(e.date),
            description: e.notes.isEmpty ? e.title : '${e.title} — ${e.notes}',
            submit: e.status != 'Draft',
          );
          sid = intOrNull(res['id']);
          if (sid != null) _expenseIds[e.id] = sid;
          _expenseStatus[e.id] = e.status;
          return;
        }
        final prev = _expenseStatus[e.id] ?? e.status;
        if (e.status == prev) return;
        switch (e.status) {
          case 'Approved':
            await _api.approveExpense(sid);
          case 'Rejected':
            await _api.rejectExpense(sid, comments: e.notes.isEmpty ? 'Rejected' : e.notes);
          case 'Reimbursed':
            await _api.markExpensePaid(sid);
          case 'Pending':
            await _api.submitExpense(sid);
        }
        _expenseStatus[e.id] = e.status;
      });

  @override
  Future<void> saveAsset(Asset a, {bool isNew = false}) =>
      _run('saveAsset', () async {
        final id = _idOf(_assetIds, a.id);
        if (isNew || id == null) {
          final res = await _api.createAsset(
            assetTag: a.serial.isEmpty ? _code(a.name) : a.serial,
            name: a.name,
            category: a.type,
            serialNumber: a.serial.isEmpty ? null : a.serial,
            imageBytes: a.imageBytes,
            imageName: a.imageName,
          );
          final newId = intOrNull(res['id']);
          if (newId != null) _assetIds[a.id] = newId;
          a.hasImage = boolOf(res['has_image']) || a.imageBytes != null;
        } else {
          await _api.updateAsset(id, {
            'name': a.name,
            'category': a.type,
            'serial_number': a.serial.isEmpty ? null : a.serial,
            'status': switch (a.status) {
              'Assigned' => 'assigned',
              'Under Repair' => 'maintenance',
              'Retired' => 'retired',
              _ => 'available',
            },
          });
        }
      });

  @override
  Future<Uint8List?> loadAssetImage(Asset a) async {
    final id = _idOf(_assetIds, a.id);
    if (id == null) return null;
    try {
      return await _api.assetImage(id);
    } on ApiException catch (e) {
      throw RepoWriteException(e.message);
    }
  }

  @override
  Future<void> assignAsset(Asset a, String? employeeId) =>
      _run('assignAsset', () async {
        final id = _idOf(_assetIds, a.id);
        if (id == null) return;
        final staffId = int.tryParse(employeeId ?? '');
        if (staffId == null) {
          await _api.returnAsset(id);
        } else {
          await _api.assignAsset(id, staffId: staffId);
        }
      });

  @override
  Future<void> saveTicket(Ticket t, {bool isNew = false}) =>
      _run('saveTicket', () async {
        if (!isNew) return;
        final res = await _api.createTicket(
          subject: t.subject,
          description: t.messages.isEmpty ? t.subject : t.messages.first.text,
          categoryId: _ticketCatIds[t.category],
          priority: t.priority.toLowerCase(),
        );
        final newId = intOrNull(res['id']);
        if (newId != null) _ticketIds[t.id] = newId;
      });

  @override
  Future<void> replyTicket(Ticket t, String text) => _run('replyTicket', () async {
        final id = _idOf(_ticketIds, t.id);
        if (id != null) await _api.commentOnTicket(id, text);
      });

  @override
  Future<void> setTicketStatus(Ticket t, String status) => _run('setTicketStatus', () async {
        final id = _idOf(_ticketIds, t.id);
        if (id == null) return;
        if (status == 'Closed') {
          await _api.closeTicket(id);
          return;
        }
        final api = switch (status) {
          'In Progress' => 'in_progress',
          'Waiting on you' => 'waiting_for_employee',
          'Resolved' => 'resolved',
          'Assigned' => 'assigned',
          _ => null,
        };
        if (api != null) await _api.changeTicketStatus(id, api);
      });

  @override
  Future<Map<String, String>> loadCompanySettings() async {
    try {
      final raw = await _api.adminSettings();
      return raw.map((k, v) => MapEntry(k, v?.toString() ?? ''));
    } on ApiException catch (e) {
      throw RepoWriteException(e.isForbidden ? 'Only a Super Admin can view organisation settings.' : e.message);
    }
  }

  @override
  Future<void> saveCompanySettings(Map<String, Object?> settings) =>
      _run('saveCompanySettings', () => _api.updateAdminSettings(settings));
}
