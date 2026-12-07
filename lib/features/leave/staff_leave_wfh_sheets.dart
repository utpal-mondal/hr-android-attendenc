// Leave / work from home that HR or Super Admin adds for an employee from
// their profile. Saved as already approved (POST /staff/{id}/leave and
// /staff/{id}/wfh), so it counts against the balance / skips the geofence
// straight away, exactly like the web panel's "Add leave" / "Add WFH".

import 'package:office_management/core/common.dart';

Future<void> showAddLeaveSheet(BuildContext context, Employee employee) =>
    showAppSheet<void>(context, builder: (_) => _AddLeaveSheet(employee: employee, parent: context));

Future<void> showAddWfhSheet(BuildContext context, Employee employee) =>
    showAppSheet<void>(context, builder: (_) => _AddWfhSheet(employee: employee, parent: context));

String _days(num d) => d % 1 == 0 ? d.toInt().toString() : d.toString();

class _AddLeaveSheet extends StatefulWidget {
  const _AddLeaveSheet({required this.employee, required this.parent});
  final Employee employee;

  /// The profile's context, for the snackbar after the sheet closes.
  final BuildContext parent;

  @override
  State<_AddLeaveSheet> createState() => _AddLeaveSheetState();
}

class _AddLeaveSheetState extends State<_AddLeaveSheet> {
  final _formKey = GlobalKey<FormState>();
  final _reason = TextEditingController();
  String? _type;
  RequestDates _dates = const RequestDates(RequestSpan.single, null, null);
  bool _busy = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final from = _dates.from!;
    final to = _dates.to ?? from;
    setState(() => _busy = true);
    final app = context.read<AppController>();
    final ok = await app.addLeaveFor(widget.employee.id,
        type: _type!, from: from, to: to, halfDay: _dates.isHalfDay, reason: _reason.text.trim());
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return; // error already shown
    Navigator.pop(context);
    if (widget.parent.mounted) showAppSnack(widget.parent, '$_type added for ${widget.employee.name}.');
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final today = dateOnly(DateTime.now());
    LeaveBalance? bal;
    for (final b in app.balancesFor(widget.employee.id)) {
      if (b.type == _type) bal = b;
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Form(
        key: _formKey,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Add leave for ${widget.employee.name}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const Gap(4),
          Text('Saved as approved and taken from their balance.', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
          const Gap(16),
          AppDropdown<String>(
            label: 'Leave type',
            hint: 'Select leave type',
            items: app.leaveTypes,
            value: _type,
            validator: (v) => v == null ? 'Please select a leave type' : null,
            onChanged: (v) => setState(() => _type = v),
          ),
          if (bal != null && bal.total > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Balance: ${_days(bal.remaining)} of ${_days(bal.total)} day(s) left',
                  style: TextStyle(fontSize: 12.5, color: bal.remaining > 0 ? AppColors.teal : AppColors.danger, fontWeight: FontWeight.w600)),
            ),
          const Gap(16),
          RequestDurationField(
            value: _dates,
            holidays: context.read<AppController>().holidayDates,
            allowHalfDay: true,
            // Past days are allowed (e.g. recording a sick day afterwards);
            // the server refuses months whose payroll is locked.
            firstDate: DateTime(today.year - 1, 1, 1),
            lastDate: DateTime(today.year + 1, 12, 31),
            onChanged: (v) => setState(() => _dates = v),
          ),
          const Gap(14),
          AppTextField(label: 'Reason (optional)', controller: _reason, maxLines: 3),
          const Gap(20),
          AppButton(label: 'Add leave', icon: Icons.check, expand: true, loading: _busy, onPressed: _busy ? null : _save),
        ]),
      ),
    );
  }
}

class _AddWfhSheet extends StatefulWidget {
  const _AddWfhSheet({required this.employee, required this.parent});
  final Employee employee;
  final BuildContext parent;

  @override
  State<_AddWfhSheet> createState() => _AddWfhSheetState();
}

class _AddWfhSheetState extends State<_AddWfhSheet> {
  final _formKey = GlobalKey<FormState>();
  final _reason = TextEditingController();
  RequestDates _dates = const RequestDates(RequestSpan.single, null, null);
  bool _busy = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final from = _dates.from!;
    final to = _dates.to ?? from;
    setState(() => _busy = true);
    final ok = await context.read<AppController>().addWfhFor(widget.employee.id, from: from, to: to, reason: _reason.text.trim());
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return; // error already shown
    Navigator.pop(context);
    final when = sameDay(from, to) ? 'on ${Fmt.date(from)}' : 'from ${Fmt.dateShort(from)} to ${Fmt.date(to)}';
    if (widget.parent.mounted) showAppSnack(widget.parent, '${widget.employee.name} can work from home $when.');
  }

  @override
  Widget build(BuildContext context) {
    final today = dateOnly(DateTime.now());
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Form(
        key: _formKey,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Add WFH for ${widget.employee.name}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const Gap(4),
          Text('Saved as approved; check-in skips the office location on these days. '
              'For a past day, correct the attendance instead.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
          const Gap(16),
          RequestDurationField(
            value: _dates,
            holidays: context.read<AppController>().holidayDates,
            firstDate: today,
            lastDate: DateTime(today.year + 1, 12, 31),
            onChanged: (v) => setState(() => _dates = v),
          ),
          const Gap(14),
          AppTextField(label: 'Reason (optional)', controller: _reason, maxLines: 3),
          const Gap(20),
          AppButton(label: 'Add WFH', icon: Icons.check, expand: true, loading: _busy, onPressed: _busy ? null : _save),
        ]),
      ),
    );
  }
}
