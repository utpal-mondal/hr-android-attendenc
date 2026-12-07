import 'package:office_management/core/common.dart';
import 'package:office_management/shared/stats.dart';

class ManagerDashboardScreen extends StatelessWidget {
  const ManagerDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    return PageScaffold(
      title: app.loaded ? '${Fmt.greeting()}, ${app.me.firstName}' : 'Dashboard',
      subtitle: 'Team overview - ${Fmt.fullDate(DateTime.now())}',
      showAccount: true,
      actions: [
        if (Responsive.isMobile(context))
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => context.go('/manager/notifications'),
            icon: Badge(isLabelVisible: app.unreadCount > 0, label: Text('${app.unreadCount}'), child: const Icon(Icons.notifications_none)),
          ),
      ],
      builder: (context) {
        final today = dateOnly(DateTime.now());
        final team = app.team;
        final ids = app.teamIds;
        final c = statusCounts(app, ids, today);
        final pending = app.approvals(employeeIds: ids).where((a) => a.status == RequestStatus.pending).toList();
        // Same rule as the attendance board's "Checked in" tile, so the
        // number matches the list the card opens.
        final checkedIn = ids.where((id) => app.recordOn(id, today)?.checkIn != null).length;

        final stats = ResponsiveGrid(minTileWidth: 150, spacing: 12, children: [
          StatCard(label: 'Team size', value: '${team.length}', icon: Icons.groups_outlined, color: AppColors.navy, onTap: () => context.go('/manager/team')),
          StatCard(label: 'Present today', value: '$checkedIn', icon: Icons.check_circle_outline, color: AppColors.success, onTap: () => context.go('/manager/attendance?filter=present')),
          StatCard(label: 'Late', value: '${c[AttendanceStatus.late] ?? 0}', icon: Icons.watch_later_outlined, color: AppColors.warning, onTap: () => context.go('/manager/attendance?filter=late')),
          StatCard(label: 'On leave', value: '${c[AttendanceStatus.leave] ?? 0}', icon: Icons.beach_access_outlined, color: AppColors.purple, onTap: () => context.go('/manager/attendance?filter=leave')),
          StatCard(label: 'WFH', value: '${c[AttendanceStatus.wfh] ?? 0}', icon: Icons.home_work_outlined, color: AppColors.info, onTap: () => context.go('/manager/attendance?filter=wfh')),
          StatCard(label: 'Pending approvals', value: '${pending.length}', icon: Icons.approval, color: AppColors.orange, onTap: () => context.go('/manager/approvals')),
        ]);

        final left = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(title: 'Team status today', actionLabel: 'View team', onAction: () => context.go('/manager/team')),
            ResponsiveGrid(minTileWidth: 320, spacing: 10, children: [
              for (final e in team)
                EmployeeCard(
                  employee: e,
                  badge: attendanceBadge(app.statusOn(e.id, today)),
                  onTap: () => context.push('/manager/team/${e.id}'),
                ),
            ]),
          ],
        );

        final right = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(title: 'Needs your approval', actionLabel: 'Open', onAction: () => context.go('/manager/approvals')),
            if (pending.isEmpty)
              const AppCard(child: EmptyState(title: 'All caught up', message: 'No pending requests from your team.', icon: Icons.task_alt))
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
          children: [stats, const Gap(22), TwoColumn(left: left, right: right, leftFlex: 3, rightFlex: 2, breakpoint: 950)],
        );
      },
    );
  }
}
