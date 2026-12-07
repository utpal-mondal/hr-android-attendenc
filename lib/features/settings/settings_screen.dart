import 'package:office_management/core/common.dart';
import '../../data/api/office_api_client.dart' hide Json;
import '../../data/notify/checkout_reminder.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Widget _section(String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SectionHeader(title: title),
          AppCard(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), child: Column(children: children)),
        ]),
      );

  Widget _switch(String title, String sub, bool value, ValueChanged<bool> onChanged) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(sub, style: const TextStyle(fontSize: 12.5)),
        value: value,
        onChanged: onChanged,
      );

  void _changePassword(BuildContext context) {
    final formKey = GlobalKey<FormState>();
    final current = TextEditingController();
    final next = TextEditingController();
    final confirm = TextEditingController();
    final api = context.read<AuthController>().api;
    var busy = false;
    var showCur = false, showNext = false, showConfirm = false;
    showAppSheet<void>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          Widget eye(bool visible, VoidCallback toggle) => IconButton(
                icon: Icon(visible ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 20, color: AppColors.textSecondary),
                onPressed: toggle,
              );
          return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Form(
            key: formKey,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Change password', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 16),
              AppTextField(label: 'Current password', controller: current, obscure: !showCur, suffix: eye(showCur, () => setS(() => showCur = !showCur)), validator: (v) => (v == null || v.isEmpty) ? 'Required' : null),
              const SizedBox(height: 14),
              AppTextField(label: 'New password', controller: next, obscure: !showNext, suffix: eye(showNext, () => setS(() => showNext = !showNext)), validator: (v) => (v == null || v.length < 8) ? 'Use at least 8 characters' : null),
              const SizedBox(height: 14),
              AppTextField(label: 'Confirm new password', controller: confirm, obscure: !showConfirm, suffix: eye(showConfirm, () => setS(() => showConfirm = !showConfirm)), validator: (v) => v != next.text ? 'Passwords do not match' : null),
              const SizedBox(height: 20),
              AppButton(
                label: 'Update password',
                expand: true,
                loading: busy,
                onPressed: () async {
                  if (!formKey.currentState!.validate()) return;
                  if (api == null) {
                    Navigator.pop(ctx);
                    showAppSnack(context, 'Password updated (demo).');
                    return;
                  }
                  setS(() => busy = true);
                  try {
                    await api.changePassword(
                      currentPassword: current.text,
                      newPassword: next.text,
                      confirmation: confirm.text,
                    );
                    if (!ctx.mounted) return;
                    Navigator.pop(ctx);
                    showAppSnack(context, 'Password updated. Use the new password next time you sign in.');
                  } catch (e) {
                    if (!ctx.mounted) return;
                    setS(() => busy = false);
                    showAppSnack(ctx, e is ApiException ? e.message : 'Could not update the password. Please try again.', error: true);
                  }
                },
              ),
            ]),
          ),
        );
        },
      ),
    );
    // The three controllers are left to the GC: disposing them when the sheet
    // future completes would race the sheet's closing animation.
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: 'Settings',
      shimmer: ShimmerLayout.list,
      maxWidth: 760,
      builder: (context) {
        final app = context.watch<AppController>();
        final auth = context.watch<AuthController>();
        final me = app.me;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppCard(
              child: Row(children: [
                AvatarWidget(name: me.name, size: 56),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(me.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                    Text(me.email, style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                    const SizedBox(height: 6),
                    StatusBadge(label: (app.role ?? UserRole.employee).label, color: AppColors.teal),
                  ]),
                ),
              ]),
            ),
            const Gap(20),
            _section('Notifications', [
              _switch('Push notifications', 'Approvals, reminders and announcements', auth.pushNotifications, (v) => auth.update(() => auth.pushNotifications = v)),
              const Divider(),
              _switch('Email alerts', 'Daily summary and important updates', auth.emailAlerts, (v) => auth.update(() => auth.emailAlerts = v)),
              const Divider(),
              _switch('Check-out reminder', 'Remind me to check out at the end of my shift', auth.attendanceReminders, (v) => auth.update(() => auth.attendanceReminders = v)),
              if (auth.attendanceReminders) ...[
                const Divider(),
                _CheckOutReminderOptions(auth: auth),
              ],
            ]),
            _section('Security', [
              // Biometric lock / two-factor switches were removed: they were not
              // implemented, and a security toggle that does nothing misleads users.
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.lock_outline, color: AppColors.teal),
                title: const Text('Change password', style: TextStyle(fontWeight: FontWeight.w600)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _changePassword(context),
              ),
            ]),
            _section('Preferences', [
              _switch('Dark mode', 'Dark colours for this app on this phone', auth.darkMode, (v) => auth.update(() => auth.darkMode = v)),
              const Divider(),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: TextSizePicker(auth: auth),
              ),
            ]),
            _section('About', [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.info_outline, color: AppColors.teal),
                title: Text(auth.isApiMode ? 'HRM Matainja' : 'HRM Matainja demo'),
                subtitle: Text(auth.isApiMode ? 'Version 1.0.0' : 'Version 1.0.0 - static demo data'),
              ),
              if (app.role == UserRole.employee) ...[
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.help_outline, color: AppColors.teal),
                  title: const Text('Help & support', style: TextStyle(fontWeight: FontWeight.w600)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/employee/help'),
                ),
              ],
            ]),
            AppButton(label: 'Log out', icon: Icons.logout, type: AppButtonType.destructive, expand: true, onPressed: () => performLogout(context)),
          ],
        );
      },
    );
  }
}

/// Settings > Check-out reminder: the type and its minutes (10 / 20 / 30).
/// Times come from [checkOutReminderSlots]: Default = 10 min before shift
/// end, then 20, 30, 10 ... min apart (up to 2 h); Custom = the chosen minutes before shift
/// end, then every that many minutes after it (up to 2 h).
class _CheckOutReminderOptions extends StatelessWidget {
  const _CheckOutReminderOptions({required this.auth});

  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    final custom = auth.checkOutReminderCustom;
    final minutes = checkOutReminderChoices.contains(auth.checkOutReminderMinutes) ? auth.checkOutReminderMinutes : checkOutReminderChoices.first;
    final app = context.watch<AppController>();
    final s = app.shiftFor(app.me.id);
    final end = DateTime(2000, 1, 1, s.endHour, s.endMinute);
    final slots = checkOutReminderSlots(end, custom: custom, minutes: minutes);
    final times = slots.map((x) => Fmt.time(x.at)).toList();
    final summary = custom
        ? 'At ${times.first} ($minutes min before your shift ends at ${Fmt.time(end)}), then every $minutes min '
            '(${times[1]}, ${times[2]} ... ${times.last}) until you check out.'
        : 'At ${times.join(', ')}: 10 min before your shift ends at ${Fmt.time(end)}, then 20, 30 '
            'and 10 min apart for 2 hours, until you check out.';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Reminder type', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Default'), icon: Icon(Icons.repeat, size: 18)),
            ButtonSegment(value: true, label: Text('Custom'), icon: Icon(Icons.tune, size: 18)),
          ],
          selected: {custom},
          onSelectionChanged: (s) => auth.update(() => auth.checkOutReminderCustom = s.first),
        ),
        if (custom) ...[
          const SizedBox(height: 14),
          const Text('Remind me every', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          AppFilterChips<int>(
            options: checkOutReminderChoices,
            selected: minutes,
            labelOf: (m) => '$m min',
            onSelected: (m) => auth.update(() => auth.checkOutReminderMinutes = m),
          ),
        ],
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.notifications_active_outlined, size: 16, color: AppColors.teal),
          const SizedBox(width: 6),
          Expanded(child: Text(summary, style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary))),
        ]),
      ]),
    );
  }
}

/// "Text size" label and Small / Normal / Large on one row (both settings
/// pages). The label shrinks first if the row is tight.
class TextSizePicker extends StatelessWidget {
  const TextSizePicker({super.key, required this.auth});

  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      const Expanded(
        child: Text('Text size', style: TextStyle(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
      ),
      const SizedBox(width: 12),
      SegmentedButton<double>(
        showSelectedIcon: false,
        style: SegmentedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        segments: const [
          ButtonSegment(value: 0.9, label: Text('Small')),
          ButtonSegment(value: 1.0, label: Text('Normal')),
          ButtonSegment(value: 1.15, label: Text('Large')),
        ],
        selected: {auth.textScale},
        onSelectionChanged: (s) => auth.update(() => auth.textScale = s.first),
      ),
    ]);
  }
}
