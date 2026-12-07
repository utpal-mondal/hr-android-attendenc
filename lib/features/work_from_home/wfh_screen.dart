import 'package:office_management/core/common.dart';
import 'package:office_management/features/leave/allowance_widgets.dart';

class WfhScreen extends StatefulWidget {
  const WfhScreen({super.key});

  @override
  State<WfhScreen> createState() => _WfhScreenState();
}

class _WfhScreenState extends State<WfhScreen> {
  RequestStatus? _filter;

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: 'Work From Home',
      subtitle: 'Remote work requests',
      actions: [
        AppButton(label: 'Request', icon: Icons.add, compact: true, onPressed: () => openApplyWfh(context)),
        const SizedBox(width: 8),
      ],
      builder: (context) {
        final app = context.watch<AppController>();
        final balance = app.wfhBalanceFor(app.me.id);
        final blocked = app.wfhBlockedReason;
        final list = app.wfhFor(app.me.id).where((w) => _filter == null || w.status == _filter).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(title: 'Work from home allowance', subtitle: 'Your days for ${DateTime.now().year}, set by HR. Wednesdays are WFH for everyone and not counted.'),
            if (blocked != null) ...[AllowanceNotice(blocked), const Gap(12)],
            if (balance == null)
              AppCard(child: Text('Your work from home balance is not available right now. Pull down to refresh.', style: TextStyle(color: AppColors.textSecondary)))
            else
              AllowanceCard(balance: balance, color: AppColors.info, icon: Icons.home_work_outlined),
            const Gap(16),
            const UpcomingHolidaysCard(allPath: '/employee/holidays'),
            const Gap(20),
            const SectionHeader(title: 'Request history'),
            AppFilterChips<RequestStatus?>(
              options: const [null, RequestStatus.pending, RequestStatus.approved, RequestStatus.rejected],
              selected: _filter,
              labelOf: (s) => s == null ? 'All' : s.label,
              onSelected: (s) => setState(() => _filter = s),
            ),
            const Gap(14),
            if (list.isEmpty)
              AppCard(child: EmptyState(title: 'No WFH requests', message: 'Request remote work when you need it.', icon: Icons.home_work_outlined, actionLabel: 'Request WFH', onAction: () => openApplyWfh(context)))
            else
              ResponsiveGrid(minTileWidth: 400, children: [
                for (final w in list)
                  AppCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Expanded(
                            child: Text(sameDay(w.from, w.to) ? Fmt.date(w.from) : '${Fmt.dateShort(w.from)} - ${Fmt.date(w.to)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                          ),
                          requestBadge(w.status),
                        ]),
                        const Gap(6),
                        Text('${w.days} day(s)', style: TextStyle(color: AppColors.info, fontWeight: FontWeight.w600, fontSize: 13)),
                        const Gap(6),
                        Text(w.reason),
                        const Gap(6),
                        IconText(Icons.schedule, 'Applied ${Fmt.dateShort(w.appliedOn)}'),
                      ],
                    ),
                  ),
              ]),
          ],
        );
      },
    );
  }
}
