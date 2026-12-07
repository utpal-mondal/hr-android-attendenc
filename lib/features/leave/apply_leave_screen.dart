import 'package:office_management/core/common.dart';
import 'package:office_management/features/leave/allowance_widgets.dart';

class ApplyLeaveScreen extends StatefulWidget {
  const ApplyLeaveScreen({super.key});

  @override
  State<ApplyLeaveScreen> createState() => _ApplyLeaveScreenState();
}

class _ApplyLeaveScreenState extends State<ApplyLeaveScreen> {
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

  double _days() => _dates.workingDaysExcept(context.read<AppController>().holidayDates);

  static String _fmt(double v) => v % 1 == 0 ? v.toInt().toString() : v.toString();

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final app = context.read<AppController>();
    final from = _dates.from!;
    final to = _dates.to ?? from;
    if (_days() == 0) {
      showAppSnack(context, 'Pick at least one working day (weekends and holidays are not counted).', error: true);
      return;
    }
    LeaveBalance? bal;
    for (final b in app.balancesFor(app.me.id)) {
      if (b.type == _type) {
        bal = b;
        break;
      }
    }
    // The API checks the balance again on submit.
    final blocked = app.leaveTypeBlockedReason(_type!);
    if (blocked != null) {
      showAllowanceMessage(context, blocked, title: 'No ${_type!} left');
      return;
    }
    if (bal != null && bal.limited && _days() > bal.remaining) {
      showAllowanceMessage(context, 'You have only ${_fmt(bal.remaining)} of ${_fmt(bal.total)} days of ${bal.type} left; this request needs ${_fmt(_days())}.',
          title: 'Not enough ${bal.type}');
      return;
    }
    final clash = app.overlappingLeave(from, to);
    if (clash != null) {
      showAppSnack(context, 'You already have a ${clash.type} request (${clash.status.label}) for these dates.', error: true);
      return;
    }
    setState(() => _busy = true);
    final ok = await app.submitLeave(type: _type!, from: from, to: to, halfDay: _dates.isHalfDay, reason: _reason.text.trim(), attachment: false);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return; // error already shown
    await showSuccessDialog(context, title: 'Request submitted', message: 'Your $_type request for ${_days() % 1 == 0 ? _days().toInt() : _days()} day(s) was sent to your manager for approval.');
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: 'Apply for Leave',
      shimmer: ShimmerLayout.list,
      maxWidth: 720,
      builder: (context) {
        final app = context.watch<AppController>();
        final balances = app.balancesFor(app.me.id);
        final today = dateOnly(DateTime.now());
        final blockedAll = app.leaveBlockedReason;
        if (blockedAll != null) {
          // Nothing left of any allowance: only the message, no form.
          return AppCard(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AllowanceNotice(blockedAll),
              const Gap(16),
              AppButton(label: 'Back', type: AppButtonType.secondary, expand: true, onPressed: () => context.pop()),
            ]),
          );
        }
        LeaveBalance? bal;
        if (_type != null) {
          for (final b in balances) {
            if (b.type == _type) {
              bal = b;
              break;
            }
          }
        }
        final typeBlocked = _type == null ? null : app.leaveTypeBlockedReason(_type!);
        return AppCard(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppDropdown<String>(
                  label: 'Leave type',
                  hint: 'Select leave type',
                  items: app.leaveTypes,
                  value: _type,
                  validator: (v) => v == null ? 'Please select a leave type' : null,
                  onChanged: (v) => setState(() => _type = v),
                ),
                if (typeBlocked != null)
                  Padding(padding: const EdgeInsets.only(top: 10), child: AllowanceNotice(typeBlocked))
                else if (bal != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                        bal.limited ? 'Available balance: ${_fmt(bal.remaining)} of ${_fmt(bal.total)} day(s)' : 'Unpaid leave - no limit',
                        style: TextStyle(fontSize: 12.5, color: AppColors.teal, fontWeight: FontWeight.w600)),
                  ),
                const Gap(18),
                RequestDurationField(
                  value: _dates,
                  holidays: context.read<AppController>().holidayDates,
                  allowHalfDay: true,
                  firstDate: DateTime(today.year, today.month - 1, 1),
                  lastDate: DateTime(today.year + 1, 12, 31),
                  onChanged: (v) => setState(() => _dates = v),
                ),
                const Gap(16),
                AppTextField(
                  label: 'Reason',
                  controller: _reason,
                  maxLines: 4,
                  hint: 'Briefly describe the reason for your leave',
                  validator: (v) => (v == null || v.trim().length < 10) ? 'Please enter at least 10 characters' : null,
                ),
                const Gap(22),
                AppButton(label: 'Submit request', expand: true, loading: _busy, onPressed: typeBlocked != null ? null : _submit),
              ],
            ),
          ),
        );
      },
    );
  }
}
