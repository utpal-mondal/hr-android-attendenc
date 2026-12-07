import 'package:office_management/core/common.dart';
import 'package:office_management/features/attendance/punch_location_view.dart';
import 'package:office_management/features/leave/allowance_widgets.dart';
import 'package:office_management/features/leave/staff_leave_wfh_sheets.dart';

class EmployeeDetailScreen extends StatelessWidget {
  const EmployeeDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: 'Employee Profile',
      shimmer: ShimmerLayout.list,
      builder: (context) {
        final app = context.watch<AppController>();
        final e = app.employeeById(id);
        if (e == null) return const EmptyState(title: 'Employee not found', icon: Icons.person_off_outlined);
        final role = app.role;
        final canSeePrivate = role == UserRole.hr || role == UserRole.manager || e.id == app.me.id;
        return EmployeeProfileBody(employee: e, canSeePrivate: canSeePrivate);
      },
    );
  }
}

enum _Period {
  thisMonth('This month'),
  lastMonth('Last month'),
  last30('Last 30 days'),
  thisYear('This year'),
  custom('Custom range');

  const _Period(this.label);
  final String label;
}

class _Info extends StatelessWidget {
  const _Info(this.k, this.v);
  final String k;
  final String v;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 120, child: Text(k, style: TextStyle(color: AppColors.textSecondary, fontSize: 13))),
            Expanded(child: Text(v.isEmpty ? '-' : v, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5))),
          ],
        ),
      );
}

/// Profile header + tabbed details, shared by directory, team, admin and "My profile".
class EmployeeProfileBody extends StatefulWidget {
  const EmployeeProfileBody({super.key, required this.employee, this.canSeePrivate = true, this.footer});
  final Employee employee;
  final bool canSeePrivate;
  final Widget? footer;

  @override
  State<EmployeeProfileBody> createState() => _EmployeeProfileBodyState();
}

class _EmployeeProfileBodyState extends State<EmployeeProfileBody> {
  int _tab = 0;
  bool _showPassword = false;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final e = widget.employee;
    final manager = e.managerId == null ? null : app.employeeById(e.managerId!);
    final tabs = ['Overview', if (widget.canSeePrivate) 'Attendance', if (widget.canSeePrivate) 'Leave'];
    // Email / Call are for managers and admins reaching an employee; regular
    // employees don't get them, and nobody gets them on their own profile.
    final canContact = (app.role == UserRole.manager || app.role == UserRole.hr) && e.id != app.me.id;
    if (_tab >= tabs.length) _tab = 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppCard(
          padding: const EdgeInsets.all(20),
          child: Wrap(
            spacing: 18,
            runSpacing: 14,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AvatarWidget(name: e.name, size: 76),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 200, maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                    Text(e.designation, style: TextStyle(color: AppColors.textSecondary)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 6, children: [
                      StatusBadge(label: e.department, color: AppColors.info),
                      StatusBadge(label: e.role.label, color: AppColors.purple),
                      StatusBadge(label: e.active ? 'Active' : 'Inactive', color: e.active ? AppColors.success : AppColors.textSecondary),
                    ]),
                  ],
                ),
              ),
              if (canContact)
                Wrap(spacing: 10, runSpacing: 10, children: [
                AppButton(label: 'Email', icon: Icons.mail_outline, type: AppButtonType.secondary, compact: true, onPressed: e.email.isEmpty ? null : () => openExternal(context, Uri(scheme: 'mailto', path: e.email), failMessage: 'No email app found on this phone.')),
                AppButton(label: 'Call', icon: Icons.call_outlined, type: AppButtonType.secondary, compact: true, onPressed: e.phone.trim().isEmpty ? null : () => openExternal(context, Uri(scheme: 'tel', path: e.phone.replaceAll(RegExp(r'[^0-9+]'), '')), failMessage: 'This device cannot make calls.')),
              ]),
            ],
          ),
        ),
        const Gap(16),
        AppFilterChips<int>(options: List.generate(tabs.length, (i) => i), selected: _tab, labelOf: (i) => tabs[i], onSelected: (i) => setState(() => _tab = i)),
        const Gap(16),
        if (_tab == 0) _overview(e, manager?.name, app),
        if (_tab == 1 && widget.canSeePrivate) _attendance(app, e),
        if (_tab == 2 && widget.canSeePrivate) _leave(app, e),
        if (widget.footer != null) ...[const Gap(20), widget.footer!],
      ],
    );
  }

  Widget _overview(Employee e, String? managerName, AppController app) {
    final months = (DateTime.now().difference(e.joinDate).inDays / 30).floor();
    final personal = AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Personal information', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
        const Gap(8),
        _Info('Email', e.email),
        _Info('Phone', widget.canSeePrivate ? e.phone : 'Hidden'),
        _Info('Gender', e.gender),
        _Info('Address', widget.canSeePrivate ? e.address : 'Hidden'),
        _Info('Emergency', widget.canSeePrivate ? e.emergencyContact : 'Hidden'),
      ]),
    );
    final employment = AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Employment details', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
        const Gap(8),
        _Info('Employee ID', e.id),
        _Info('Department', e.department),
        _Info('Designation', e.designation),
        _Info('Branch', e.branch),
        _Info('Shift', e.shift),
        _Info('Reports to', managerName ?? '-'),
        // Temporary password: HR only, masked until tapped.
        if (e.initialPassword != null && app.role == UserRole.hr)
          InkWell(
            onTap: () => setState(() => _showPassword = !_showPassword),
            child: Row(children: [
              Expanded(child: _Info('Login password', _showPassword ? e.initialPassword! : '••••••••')),
              Icon(_showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 18, color: AppColors.textSecondary),
            ]),
          ),
        _Info('Type', e.employmentType),
        _Info('Joined', '${Fmt.date(e.joinDate)} ($months months)'),
      ]),
    );
    return TwoColumn(left: personal, right: employment, leftFlex: 1, rightFlex: 1);
  }

  // ------------------------------------------------------ attendance period

  _Period _period = _Period.thisMonth;
  DateTimeRange? _custom;
  int _shown = _pageSize;
  bool _fetching = false;
  String? _fetchError;
  String? _failedKey;

  static const _pageSize = 10;

  /// Managers, HR and Super Admin pick the period; an employee viewing their
  /// own profile sees the last 30 days.
  bool _canFilter(AppController app) => app.role == UserRole.manager || app.role == UserRole.hr;

  DateTimeRange _rangeOf(_Period p) {
    final t = dateOnly(DateTime.now());
    return switch (p) {
      _Period.thisMonth => DateTimeRange(start: DateTime(t.year, t.month, 1), end: t),
      _Period.lastMonth => DateTimeRange(start: DateTime(t.year, t.month - 1, 1), end: DateTime(t.year, t.month, 0)),
      _Period.last30 => DateTimeRange(start: DateTime(t.year, t.month, t.day - 29), end: t),
      _Period.thisYear => DateTimeRange(start: DateTime(t.year, 1, 1), end: t),
      _Period.custom => _custom ?? DateTimeRange(start: DateTime(t.year, t.month, 1), end: t),
    };
  }

  Future<void> _pickCustom() async {
    final t = dateOnly(DateTime.now());
    final picked = await showTypedDateRangeDialog(
      context,
      firstDate: DateTime(t.year - 2, 1, 1),
      lastDate: t,
      initial: _custom ?? _rangeOf(_period),
      title: 'Select attendance period',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _custom = DateTimeRange(start: dateOnly(picked.start), end: dateOnly(picked.end));
      _period = _Period.custom;
      _shown = _pageSize;
    });
  }

  /// Loads the period from the server when it is older than the startup data.
  void _ensureLoaded(AppController app, String empId, DateTimeRange r) {
    final key = '$empId|${r.start}|${r.end}';
    if (_fetching || key == _failedKey || app.hasAttendanceRange(empId, r.start, r.end)) return;
    _fetching = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      setState(() {}); // show the spinner
      final err = await app.ensureAttendanceFor(empId, r.start, r.end);
      if (!mounted) return;
      setState(() {
        _fetching = false;
        _fetchError = err;
        _failedKey = err == null ? null : key;
      });
    });
  }

  Widget _attendance(AppController app, Employee e) {
    final canFilter = _canFilter(app);
    final range = canFilter ? _rangeOf(_period) : _rangeOf(_Period.last30);
    if (canFilter) _ensureLoaded(app, e.id, range);
    final records = app.attendanceBetween(range.start, range.end, ids: {e.id})..sort((a, b) => b.date.compareTo(a.date));
    final s = AttendanceSummary.of(records);
    final total = records.fold(Duration.zero, (t, a) => t + (a.checkOut == null ? Duration.zero : a.worked));
    final rangeText = sameDay(range.start, range.end) ? Fmt.dmy(range.start) : '${Fmt.dmy(range.start)} - ${Fmt.dmy(range.end)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (canFilter) ...[
          AppFilterChips<_Period>(
            options: _Period.values,
            selected: _period,
            labelOf: (p) => p == _Period.custom && _custom != null ? 'Custom: ${Fmt.dmy(_custom!.start)} - ${Fmt.dmy(_custom!.end)}' : p.label,
            onSelected: (p) {
              if (p == _Period.custom) {
                _pickCustom();
                return;
              }
              setState(() {
                _period = p;
                _shown = _pageSize;
              });
            },
          ),
          const Gap(12),
        ],
        Row(children: [
          Expanded(child: SectionHeader(title: canFilter ? '${_period.label}  ·  $rangeText' : 'Last 30 days')),
          if (_fetching) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
        if (_fetchError != null) ...[
          IconText(Icons.error_outline, _fetchError!, color: AppColors.danger),
          TextButton(
            onPressed: () => setState(() {
              _failedKey = null;
              _fetchError = null;
            }),
            child: const Text('Retry'),
          ),
          const Gap(8),
        ],
        ResponsiveGrid(minTileWidth: 140, spacing: 10, children: [
          StatCard(label: 'Present', value: '${s.present}', icon: Icons.check_circle_outline, color: AppColors.success),
          StatCard(label: 'Late', value: '${s.late}', icon: Icons.watch_later_outlined, color: AppColors.warning),
          StatCard(label: 'WFH', value: '${s.wfh}', icon: Icons.home_work_outlined, color: AppColors.info),
          StatCard(label: 'Leave', value: '${s.leave}', icon: Icons.beach_access_outlined, color: AppColors.purple),
          StatCard(label: 'Absent', value: '${s.absent}', icon: Icons.cancel_outlined, color: AppColors.danger),
          StatCard(label: 'Avg hours', value: s.avgHours.toStringAsFixed(1), icon: Icons.timer_outlined, color: AppColors.teal),
          StatCard(label: 'Total hours', value: Fmt.duration(total), icon: Icons.schedule, color: AppColors.navy),
        ]),
        const Gap(16),
        SectionHeader(title: 'Records (${records.length})'),
        if (records.isEmpty)
          AppCard(
            child: Text(_fetching ? 'Loading attendance...' : 'No attendance records in this period.',
                style: TextStyle(color: AppColors.textSecondary)),
          )
        else ...[
          ResponsiveGrid(minTileWidth: 400, children: [
            for (final r in records.take(_shown))
              AttendanceCard(
                record: r,
                // Tap a day to see where the check-in / check-out happened.
                onTap: r.checkIn == null ? null : () => showPunchLocationsSheet(context, r, employeeName: e.name),
              ),
          ]),
          if (records.length > _shown) ...[
            const Gap(8),
            Center(
              child: TextButton.icon(
                onPressed: () => setState(() => _shown += 20),
                icon: const Icon(Icons.expand_more),
                label: Text('Show more (${records.length - _shown} left)'),
              ),
            ),
          ],
        ],
      ],
    );
  }

  String? _balancesFetchedFor;

  Future<void> _confirmCancelLeave(AppController app, LeaveRequest l) async {
    final ok = await showConfirmDialog(context,
        title: 'Cancel leave?',
        message: '${l.type} ${sameDay(l.from, l.to) ? 'on ${Fmt.date(l.from)}' : 'from ${Fmt.dateShort(l.from)} to ${Fmt.date(l.to)}'} '
            'will be cancelled and the days go back to the balance.',
        confirmLabel: 'Cancel leave',
        cancelLabel: 'Keep',
        destructive: true);
    if (!ok || !mounted) return;
    if (await app.cancelLeaveFor(l) && mounted) showAppSnack(context, 'Leave cancelled.');
  }

  Future<void> _confirmCancelWfh(AppController app, WFHRequest w) async {
    final started = w.from.isBefore(dateOnly(DateTime.now()));
    final ok = await showConfirmDialog(context,
        title: 'Cancel work from home?',
        message: started
            ? 'This work from home has already started. It will end yesterday, so they are back in the office from today.'
            : 'Work from home ${sameDay(w.from, w.to) ? 'on ${Fmt.date(w.from)}' : 'from ${Fmt.dateShort(w.from)} to ${Fmt.date(w.to)}'} will be cancelled.',
        confirmLabel: 'Cancel WFH',
        cancelLabel: 'Keep',
        destructive: true);
    if (!ok || !mounted) return;
    if (await app.cancelWfhFor(w) && mounted) showAppSnack(context, 'Work from home cancelled.');
  }

  Widget _leave(AppController app, Employee e) {
    // HR sees the server's balance for this person, not one worked out
    // from the requests loaded on the phone.
    if (_balancesFetchedFor != e.id && (app.canManageLeave || e.id == app.me.id)) {
      _balancesFetchedFor = e.id;
      WidgetsBinding.instance.addPostFrameCallback((_) => app.ensureBalancesFor(e.id));
    }
    final manage = app.canManageLeave;
    final today = dateOnly(DateTime.now());
    final balances = app.balancesFor(e.id);
    final wfhBalance = app.wfhBalanceFor(e.id);
    final leaves = app.leavesFor(e.id).take(manage ? 8 : 4).toList();
    final wfh = app.wfhFor(e.id).where((w) => w.status != RequestStatus.rejected).take(6).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (manage && e.active) ...[
          Wrap(spacing: 10, runSpacing: 10, children: [
            AppButton(label: 'Set allowance', icon: Icons.tune, compact: true, onPressed: () => showAllowanceSheet(context, e)),
            AppButton(label: 'Add leave', icon: Icons.beach_access_outlined, type: AppButtonType.secondary, compact: true, onPressed: () => showAddLeaveSheet(context, e)),
            AppButton(label: 'Add WFH', icon: Icons.home_work_outlined, type: AppButtonType.secondary, compact: true, onPressed: () => showAddWfhSheet(context, e)),
          ]),
          const Gap(16),
        ],
        SectionHeader(title: 'Allowance ${today.year}', subtitle: manage ? 'Set by HR. At 0 left they can\'t apply.' : null),
        if (balances.isEmpty && wfhBalance == null)
          AppCard(child: Text('Balance not available right now.', style: TextStyle(color: AppColors.textSecondary)))
        else
          ResponsiveGrid(minTileWidth: 190, spacing: 10, children: [
            for (final b in balances) AllowanceCard(balance: b),
            if (wfhBalance != null) AllowanceCard(balance: wfhBalance, color: AppColors.info, icon: Icons.home_work_outlined),
          ]),
        const Gap(16),
        const SectionHeader(title: 'Recent leave requests'),
        if (leaves.isEmpty)
          AppCard(child: Text('No leave requests.', style: TextStyle(color: AppColors.textSecondary)))
        else
          ResponsiveGrid(minTileWidth: 420, children: [
            for (final l in leaves)
              LeaveCard(
                request: l,
                action: manage && l.status == RequestStatus.approved
                    ? Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () => _confirmCancelLeave(app, l),
                          icon: const Icon(Icons.event_busy_outlined, size: 18),
                          label: const Text('Cancel leave'),
                          style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                        ),
                      )
                    : null,
              ),
          ]),
        const Gap(16),
        const SectionHeader(title: 'Work from home'),
        if (wfh.isEmpty)
          AppCard(child: Text('No work from home yet.', style: TextStyle(color: AppColors.textSecondary)))
        else
          ResponsiveGrid(minTileWidth: 420, children: [
            for (final w in wfh)
              AppCard(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(Icons.home_work_outlined, color: AppColors.info, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(sameDay(w.from, w.to) ? Fmt.date(w.from) : '${Fmt.dateShort(w.from)} - ${Fmt.date(w.to)}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    requestBadge(w.status),
                  ]),
                  if (w.reason.isNotEmpty) ...[const Gap(6), Text(w.reason, style: const TextStyle(fontSize: 13.5))],
                  if (manage && w.status == RequestStatus.approved && !w.to.isBefore(today))
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () => _confirmCancelWfh(app, w),
                        icon: const Icon(Icons.event_busy_outlined, size: 18),
                        label: const Text('Cancel WFH'),
                        style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                      ),
                    ),
                ]),
              ),
          ]),
      ],
    );
  }
}
