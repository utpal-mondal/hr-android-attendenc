import 'package:office_management/core/common.dart';
import 'package:office_management/features/leave/allowance_widgets.dart';

class LeaveScreen extends StatefulWidget {
  const LeaveScreen({super.key});

  @override
  State<LeaveScreen> createState() => _LeaveScreenState();
}

class _LeaveScreenState extends State<LeaveScreen> {
  RequestStatus? _filter;

  static final _colors = [AppColors.teal, AppColors.danger, AppColors.info, AppColors.purple];

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: 'Leave',
      subtitle: 'Balances, requests and history',
      actions: [
        AppButton(label: 'Apply', icon: Icons.add, compact: true, onPressed: () => openApplyLeave(context)),
        const SizedBox(width: 8),
      ],
      builder: (context) {
        final app = context.watch<AppController>();
        final balances = app.balancesFor(app.me.id);
        final blocked = app.leaveBlockedReason;
        final all = app.leavesFor(app.me.id);
        final list = all.where((l) => _filter == null || l.status == _filter).toList();
        int count(RequestStatus s) => all.where((l) => l.status == s).length;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(title: 'Leave balance', subtitle: 'Your allowance for ${DateTime.now().year}, set by HR'),
            if (blocked != null) ...[AllowanceNotice(blocked), const Gap(12)],
            if (balances.isEmpty)
              AppCard(child: Text('Your leave balance is not available right now. Pull down to refresh.', style: TextStyle(color: AppColors.textSecondary)))
            else
              ResponsiveGrid(minTileWidth: 230, children: [
                for (var i = 0; i < balances.length; i++) AllowanceCard(balance: balances[i], color: _colors[i % _colors.length]),
              ]),
            const Gap(16),
            const UpcomingHolidaysCard(allPath: '/employee/holidays'),
            const Gap(20),
            ResponsiveGrid(minTileWidth: 150, spacing: 12, children: [
              StatCard(label: 'Pending', value: '${count(RequestStatus.pending)}', icon: Icons.hourglass_top_rounded, color: AppColors.warning),
              StatCard(label: 'Approved', value: '${count(RequestStatus.approved)}', icon: Icons.check_circle_outline, color: AppColors.success),
              StatCard(label: 'Rejected', value: '${count(RequestStatus.rejected)}', icon: Icons.cancel_outlined, color: AppColors.danger),
            ]),
            const Gap(22),
            const SectionHeader(title: 'Leave history'),
            AppFilterChips<RequestStatus?>(
              options: const [null, RequestStatus.pending, RequestStatus.approved, RequestStatus.rejected],
              selected: _filter,
              labelOf: (s) => s == null ? 'All' : s.label,
              onSelected: (s) => setState(() => _filter = s),
            ),
            const Gap(14),
            if (list.isEmpty)
              AppCard(child: EmptyState(title: 'No leave requests', message: 'Requests you submit will appear here.', icon: Icons.beach_access_outlined, actionLabel: 'Apply for leave', onAction: () => openApplyLeave(context)))
            else
              ResponsiveGrid(minTileWidth: 420, children: [for (final l in list) LeaveCard(request: l)]),
          ],
        );
      },
    );
  }

}
