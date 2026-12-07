import 'package:office_management/core/common.dart';
import 'package:office_management/features/leave/allowance_widgets.dart';
import 'package:office_management/features/manager/approvals_view.dart';

/// How allowances work, with the "give everyone the default" action.
class _AllowanceInfo extends StatelessWidget {
  const _AllowanceInfo({required this.wfh});
  final bool wfh;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final quota = app.leaveQuota;
    String n(double v) => v % 1 == 0 ? v.toInt().toString() : v.toString();
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.policy_outlined, color: wfh ? AppColors.info : AppColors.purple),
          const SizedBox(width: 12),
          Expanded(child: Text('Yearly allowance per employee', style: const TextStyle(fontWeight: FontWeight.w700))),
        ]),
        const Gap(8),
        Text(
          wfh
              ? 'Each employee gets a number of work from home days per year, set by HR on their profile (Employees > profile > Leave > Set allowance). '
                  'Wednesdays are WFH for everyone and are not counted. With 0 days left an employee can\'t request WFH.'
              : 'Each employee gets their own leave days per type, set by HR on their profile (Employees > profile > Leave > Set allowance). '
                  'With 0 days left they can\'t apply. Unpaid leave has no limit.',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        if (!wfh && quota.isNotEmpty) ...[
          const Gap(10),
          Text('Default per leave type ("Max days / year" on the admin website):', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
          const Gap(6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final q in quota.entries) StatusBadge(label: '${q.key}: ${n(q.value)} days', color: AppColors.purple),
          ]),
        ],
        if (app.canManageLeave) ...[
          const Gap(14),
          AppButton(
            label: 'Give everyone the default allowance',
            icon: Icons.group_add_outlined,
            type: AppButtonType.secondary,
            compact: true,
            onPressed: () => showDefaultAllowanceDialog(context),
          ),
        ],
      ]),
    );
  }
}

class AdminLeavesScreen extends StatelessWidget {
  const AdminLeavesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: 'Leave Management',
      subtitle: 'Company-wide leave requests and allowances',
      shimmer: ShimmerLayout.list,
      builder: (context) {
        return const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _AllowanceInfo(wfh: false),
            Gap(22),
            SectionHeader(title: 'Requests'),
            ApprovalsView(kinds: {ApprovalKind.leave}),
          ],
        );
      },
    );
  }
}

class AdminWfhScreen extends StatelessWidget {
  const AdminWfhScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: 'Work From Home',
      subtitle: 'Remote work requests and allowances',
      shimmer: ShimmerLayout.list,
      builder: (context) {
        return const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _AllowanceInfo(wfh: true),
            Gap(20),
            ApprovalsView(kinds: {ApprovalKind.wfh}),
          ],
        );
      },
    );
  }
}
