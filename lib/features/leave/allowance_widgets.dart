// Yearly leave / WFH allowances: what employees see when theirs is used up,
// and the forms HR / Super Admin use to set them.

import 'package:office_management/core/common.dart';

String _n(double v) => v % 1 == 0 ? v.toInt().toString() : v.toString();

/// Shows why the user can't apply (allowance used up) in a dialog.
Future<void> showAllowanceMessage(BuildContext context, String message, {String title = 'Nothing left to apply for'}) =>
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        icon: Icon(Icons.event_busy_outlined, color: AppColors.warning, size: 36),
        title: Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        content: Text(message, textAlign: TextAlign.center, style: TextStyle(color: AppColors.textSecondary)),
        actionsAlignment: MainAxisAlignment.center,
        actions: [AppButton(label: 'OK', compact: true, onPressed: () => Navigator.pop(ctx))],
      ),
    );

/// Opens "Apply for leave", or only shows a message when no leave is left.
void openApplyLeave(BuildContext context) {
  final reason = context.read<AppController>().leaveBlockedReason;
  if (reason != null) {
    showAllowanceMessage(context, reason, title: 'No leave left');
  } else {
    context.push('/employee/leave/apply');
  }
}

/// Opens "Request WFH", or only shows a message when no WFH days are left.
void openApplyWfh(BuildContext context) {
  final reason = context.read<AppController>().wfhBlockedReason;
  if (reason != null) {
    showAllowanceMessage(context, reason, title: 'No work from home left');
  } else {
    context.push('/employee/wfh/apply');
  }
}

/// Inline notice (orange) used in place of a form, or above a list.
class AllowanceNotice extends StatelessWidget {
  const AllowanceNotice(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AppColors.warning.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(12)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.info_outline, color: AppColors.warning, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(message, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5))),
        ]),
      );
}

/// One allowance as a card: "8 / 12 days left", progress, used / pending.
class AllowanceCard extends StatelessWidget {
  const AllowanceCard({super.key, required this.balance, this.color, this.icon});
  final LeaveBalance balance;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final b = balance;
    final c = color ?? AppColors.purple;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (icon != null) ...[Icon(icon, size: 18, color: c), const SizedBox(width: 6)],
          Expanded(child: Text(b.type, style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.textSecondary, fontSize: 13))),
        ]),
        const SizedBox(height: 6),
        if (!b.limited)
          Text('No limit', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: c, height: 1.2))
        else
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(_n(b.remaining), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: b.exhausted ? AppColors.danger : c, height: 1)),
            Flexible(
              child: Text('  / ${_n(b.total)} days left', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
            ),
          ]),
        const SizedBox(height: 12),
        if (b.limited) ...[
          LabeledProgress(value: b.total <= 0 ? 1 : ((b.used + b.pending) / b.total).clamp(0, 1).toDouble(), color: b.exhausted ? AppColors.danger : c),
          const SizedBox(height: 8),
        ],
        Text(
          b.limited && b.total <= 0
              ? 'Not set by HR yet'
              : '${_n(b.used)} used  -  ${_n(b.pending)} pending',
          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
      ]),
    );
  }
}

/// HR / Super Admin: set [employee]'s allowance for this year.
Future<void> showAllowanceSheet(BuildContext context, Employee employee) =>
    showAppSheet<void>(context, builder: (_) => _AllowanceSheet(employee: employee, parent: context));

class _AllowanceSheet extends StatefulWidget {
  const _AllowanceSheet({required this.employee, required this.parent});
  final Employee employee;
  final BuildContext parent;

  @override
  State<_AllowanceSheet> createState() => _AllowanceSheetState();
}

class _AllowanceSheetState extends State<_AllowanceSheet> {
  final _formKey = GlobalKey<FormState>();
  final Map<String, TextEditingController> _leave = {};
  late final TextEditingController _wfh;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final app = context.read<AppController>();
    final current = {for (final b in app.balancesFor(widget.employee.id)) b.type: b};
    for (final type in app.leaveTypes) {
      final b = current[type];
      if (b != null && !b.limited) continue; // unpaid: no allowance
      // Prefill: what HR set, otherwise the leave type's default.
      final days = (b != null && b.total > 0) ? b.total : (app.leaveQuota[type] ?? 0);
      _leave[type] = TextEditingController(text: _n(days));
    }
    _wfh = TextEditingController(text: _n(app.wfhBalanceFor(widget.employee.id)?.total ?? 0));
  }

  @override
  void dispose() {
    for (final c in _leave.values) {
      c.dispose();
    }
    _wfh.dispose();
    super.dispose();
  }

  String? _days(String? v) {
    final d = double.tryParse((v ?? '').trim());
    if (d == null || d < 0 || d > 366) return 'Enter 0 - 366 days';
    if ((d * 2) % 1 != 0) return 'Whole or half days only';
    return null;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    final ok = await context.read<AppController>().saveAllowances(
          widget.employee.id,
          leave: {for (final e in _leave.entries) e.key: double.parse(e.value.text.trim())},
          wfhDays: double.parse(_wfh.text.trim()),
        );
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return; // error already shown
    Navigator.pop(context);
    if (widget.parent.mounted) showAppSnack(widget.parent, 'Allowance for ${widget.employee.name} saved.');
  }

  @override
  Widget build(BuildContext context) {
    final year = DateTime.now().year;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Form(
        key: _formKey,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$year allowance for ${widget.employee.name}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const Gap(4),
          Text('Days they may take this year. Once used up they can\'t apply and see a message. Unpaid leave has no limit.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
          const Gap(16),
          for (final e in _leave.entries) ...[
            AppTextField(label: '${e.key} (days)', controller: e.value, keyboardType: const TextInputType.numberWithOptions(decimal: true), validator: _days),
            const Gap(12),
          ],
          AppTextField(label: 'Work from home (days)', controller: _wfh, keyboardType: const TextInputType.numberWithOptions(decimal: true), validator: _days),
          const Gap(6),
          Text('The company-wide WFH day (Wednesday) is not counted.', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const Gap(20),
          AppButton(label: 'Save allowance', icon: Icons.check, expand: true, loading: _busy, onPressed: _busy ? null : _save),
        ]),
      ),
    );
  }
}

/// HR / Super Admin: give everyone without an allowance this year the
/// default (each leave type's "Max days / year" + the WFH days entered).
Future<void> showDefaultAllowanceDialog(BuildContext context) async {
  final wfh = TextEditingController(text: '0');
  final formKey = GlobalKey<FormState>();
  final app = context.read<AppController>();
  final year = DateTime.now().year;
  final defaults = app.leaveQuota.entries.map((e) => '${e.key} ${_n(e.value)}').join(', ');
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text('Default allowance for $year', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      content: Form(
        key: formKey,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            'Every active employee who has no allowance yet gets: ${defaults.isEmpty ? 'no leave (no leave type has "Max days / year")' : defaults}. '
            'Allowances you already set are kept.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
          const Gap(14),
          AppTextField(
            label: 'Work from home days each',
            controller: wfh,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            validator: (v) {
              final d = double.tryParse((v ?? '').trim());
              return d == null || d < 0 || d > 366 ? 'Enter 0 - 366 days' : null;
            },
          ),
        ]),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        AppButton(label: 'Cancel', type: AppButtonType.secondary, compact: true, onPressed: () => Navigator.pop(ctx, false)),
        AppButton(label: 'Apply', compact: true, onPressed: () {
          if (formKey.currentState!.validate()) Navigator.pop(ctx, true);
        }),
      ],
    ),
  );
  // Not disposed here: the dialog's closing animation may still use it.
  final days = double.tryParse(wfh.text.trim());
  if (go != true || !context.mounted) return;
  final msg = await app.applyDefaultAllowances(wfhDays: days);
  if (msg != null && context.mounted) showAppSnack(context, msg);
}

/// The next few company holidays, to plan leave / WFH around. Holidays are
/// never taken from leave or WFH. [allPath] opens the full list.
class UpcomingHolidaysCard extends StatelessWidget {
  const UpcomingHolidaysCard({super.key, required this.allPath, this.max = 3});
  final String allPath;
  final int max;

  @override
  Widget build(BuildContext context) {
    final upcoming = context.watch<AppController>().upcomingHolidays.take(max).toList();
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.celebration_outlined, color: AppColors.teal, size: 20),
          const SizedBox(width: 8),
          const Expanded(child: Text('Upcoming holidays', style: TextStyle(fontWeight: FontWeight.w700))),
          TextButton(onPressed: () => context.push(allPath), child: const Text('See all')),
        ]),
        Text('Not counted as leave or WFH.', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        const Gap(8),
        if (upcoming.isEmpty)
          Text('No upcoming holidays.', style: TextStyle(color: AppColors.textSecondary))
        else
          for (final h in upcoming)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                SizedBox(width: 92, child: Text('${Fmt.weekday(h.date)}, ${Fmt.dateShort(h.date)}', style: TextStyle(fontSize: 13, color: AppColors.teal, fontWeight: FontWeight.w700))),
                Expanded(child: Text(h.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600))),
              ]),
            ),
      ]),
    );
  }
}
