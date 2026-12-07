import 'package:office_management/core/common.dart';
import 'package:office_management/shared/stats.dart';

class AdminDashboardScreen extends StatelessWidget {
  const AdminDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    return PageScaffold(
      title: app.loaded ? '${Fmt.greeting()}, ${app.me.firstName}' : 'Dashboard',
      subtitle: 'Organisation overview - ${Fmt.fullDate(DateTime.now())}',
      showAccount: true,
      actions: [
        if (Responsive.isMobile(context))
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => context.go('/admin/notifications'),
            icon: Badge(isLabelVisible: app.unreadCount > 0, label: Text('${app.unreadCount}'), child: const Icon(Icons.notifications_none)),
          ),
      ],
      builder: (context) {
        final today = dateOnly(DateTime.now());
        final active = app.employees.where((e) => e.active).toList();
        final ids = active.map((e) => e.id).toSet();
        final c = statusCounts(app, ids, today);
        final pending = app.approvals().where((a) => a.status == RequestStatus.pending).toList();
        // Same rule as the attendance board's "Checked in" tile, so the
        // number matches the list the card opens.
        final checkedIn = ids.where((id) => app.recordOn(id, today)?.checkIn != null).length;

        final stats = ResponsiveGrid(minTileWidth: 170, spacing: 12, children: [
          StatCard(label: 'Active employees', value: '${active.length}', icon: Icons.badge_outlined, color: AppColors.navy, onTap: () => context.go('/admin/employees')),
          StatCard(label: 'Present today', value: '$checkedIn', icon: Icons.check_circle_outline, color: AppColors.success, onTap: () => context.go('/admin/attendance?filter=present')),
          StatCard(label: 'On leave', value: '${c[AttendanceStatus.leave] ?? 0}', icon: Icons.beach_access_outlined, color: AppColors.purple, onTap: () => context.go('/admin/attendance?filter=leave')),
          StatCard(label: 'Working from home', value: '${c[AttendanceStatus.wfh] ?? 0}', icon: Icons.home_work_outlined, color: AppColors.info, onTap: () => context.go('/admin/attendance?filter=wfh')),
          StatCard(label: 'Late today', value: '${c[AttendanceStatus.late] ?? 0}', icon: Icons.watch_later_outlined, color: AppColors.warning, onTap: () => context.go('/admin/attendance?filter=late')),
          StatCard(label: 'Pending approvals', value: '${pending.length}', icon: Icons.approval, color: AppColors.orange, onTap: () => context.go('/admin/approvals')),
        ]);

        final left = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader(title: 'Quick actions'),
            ResponsiveGrid(minTileWidth: 150, spacing: 10, children: [
              _Action(Icons.person_add_alt_outlined, 'Add employee', () => context.push('/admin/employees/add')),
              _Action(Icons.campaign_outlined, 'Announce', () => context.go('/admin/announcements')),
              _Action(Icons.bar_chart_rounded, 'Reports', () => context.go('/admin/reports')),
              _Action(Icons.celebration_outlined, 'Holidays', () => context.go('/admin/holidays')),
            ]),
          ],
        );

        final right = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(title: 'Awaiting approval', actionLabel: 'Review', onAction: () => context.go('/admin/approvals')),
            if (pending.isEmpty)
              const AppCard(child: EmptyState(title: 'No pending requests', icon: Icons.task_alt))
            else
              for (final p in pending.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ApprovalCard(
                    item: p,
                    employeeName: app.nameOf(p.employeeId),
                    onApprove: () async {
                      if (await app.reviewApproval(p, RequestStatus.approved) && context.mounted) showAppSnack(context, 'Request approved.');
                    },
                    onReject: () async {
                      if (await app.reviewApproval(p, RequestStatus.rejected) && context.mounted) showAppSnack(context, 'Request rejected.');
                    },
                  ),
                ),
          ],
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [stats, const Gap(22), TwoColumn(left: left, right: right, breakpoint: 950)],
        );
      },
    );
  }
}

class _Action extends StatelessWidget {
  const _Action(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AppCard(
        onTap: onTap,
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Icon(icon, color: AppColors.teal),
          const SizedBox(width: 10),
          Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
      );
}
