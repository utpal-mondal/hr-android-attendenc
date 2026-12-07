import 'package:office_management/core/common.dart';
import 'package:office_management/features/leave/allowance_widgets.dart';

class ApplyWfhScreen extends StatefulWidget {
  const ApplyWfhScreen({super.key});

  @override
  State<ApplyWfhScreen> createState() => _ApplyWfhScreenState();
}

class _ApplyWfhScreenState extends State<ApplyWfhScreen> {
  final _formKey = GlobalKey<FormState>();
  final _reason = TextEditingController();
  RequestDates _dates = const RequestDates(RequestSpan.single, null, null);
  bool _busy = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final from = _dates.from!;
    final to = _dates.to ?? from;
    if (_dates.workingDaysExcept(context.read<AppController>().holidayDates) == 0) {
      showAppSnack(context, 'Pick at least one working day (weekends and holidays are not counted).', error: true);
      return;
    }
    final app = context.read<AppController>();
    if (app.overlappingWfh(from, to) != null) {
      showAppSnack(context, 'You already have a work from home request for these dates.', error: true);
      return;
    }
    setState(() => _busy = true);
    final ok = await app.submitWfh(from: from, to: to, reason: _reason.text.trim());
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return; // error already shown
    await showSuccessDialog(context, title: 'Request submitted', message: 'Your work from home request was sent to your manager.');
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: 'Request Work From Home',
      shimmer: ShimmerLayout.list,
      maxWidth: 720,
      builder: (context) {
        final app = context.watch<AppController>();
        final balance = app.wfhBalanceFor(app.me.id);
        final blocked = app.wfhBlockedReason;
        final today = dateOnly(DateTime.now());
        String n(double v) => v % 1 == 0 ? v.toInt().toString() : v.toString();
        if (blocked != null) {
          // Nothing left of the allowance: only the message, no form.
          return AppCard(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AllowanceNotice(blocked),
              const Gap(16),
              AppButton(label: 'Back', type: AppButtonType.secondary, expand: true, onPressed: () => context.pop()),
            ]),
          );
        }
        return AppCard(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: AppColors.info.withValues(alpha:0.08), borderRadius: BorderRadius.circular(10)),
                  child: Row(children: [
                    Icon(Icons.info_outline, size: 18, color: AppColors.info),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        balance == null
                            ? 'Your work from home balance will be checked when you submit.'
                            : '${n(balance.remaining)} of ${n(balance.total)} work from home days left in ${today.year}. Wednesdays are not counted.',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ]),
                ),
                const Gap(18),
                RequestDurationField(
                  value: _dates,
                  holidays: context.read<AppController>().holidayDates,
                  firstDate: today,
                  lastDate: DateTime(today.year + 1, 12, 31),
                  onChanged: (v) => setState(() => _dates = v),
                ),
                const Gap(16),
                AppTextField(
                  label: 'Reason',
                  controller: _reason,
                  maxLines: 4,
                  hint: 'Why do you need to work from home?',
                  validator: (v) => (v == null || v.trim().length < 10) ? 'Please enter at least 10 characters' : null,
                ),
                const Gap(22),
                AppButton(label: 'Submit request', expand: true, loading: _busy, onPressed: _submit),
              ],
            ),
          ),
        );
      },
    );
  }
}
