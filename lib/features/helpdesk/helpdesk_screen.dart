import 'package:office_management/core/common.dart';

Color _statusColor(String s) => switch (s) {
      'Resolved' || 'Closed' => AppColors.success,
      'In Progress' || 'Assigned' => AppColors.info,
      'Waiting on you' => AppColors.danger,
      _ => AppColors.warning,
    };

Color _priorityColor(String s) => switch (s) {
      'High' || 'Urgent' => AppColors.danger,
      'Medium' => AppColors.warning,
      _ => AppColors.textSecondary,
    };

/// Status as the other side reads it: the raiser sees "Waiting on you",
/// support sees "Waiting on employee".
String _statusLabel(Ticket t, {required bool handling}) =>
    handling && t.status == 'Waiting on you' ? 'Waiting on employee' : t.status;

/// Helpdesk. Employees raise tickets and follow them. With [manage] (Manager,
/// HR, Super Admin) there is also an Inbox of tickets routed to this user by
/// category ("Manager" -> the raiser's manager, "HR" -> HR, "Super Admin" ->
/// Super Admin), where they reply and move the status along.
class HelpdeskScreen extends StatefulWidget {
  const HelpdeskScreen({super.key, this.manage = false});

  final bool manage;

  @override
  State<HelpdeskScreen> createState() => _HelpdeskScreenState();
}

class _HelpdeskScreenState extends State<HelpdeskScreen> {
  String _box = 'Inbox';
  String _filter = 'Waiting';

  void _newTicket(BuildContext context) {
    final formKey = GlobalKey<FormState>();
    final subject = TextEditingController();
    final message = TextEditingController();
    String? category;
    String priority = 'Medium';

    showAppSheet<void>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final app = context.read<AppController>();
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Create ticket', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 16),
                  AppTextField(label: 'Subject', controller: subject, validator: (v) => (v == null || v.trim().length < 5) ? 'Enter a subject (min 5 characters)' : null),
                  const SizedBox(height: 14),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: AppDropdown<String>(
                        label: 'Category',
                        items: app.ticketCategories,
                        value: category,
                        validator: (v) => v == null ? 'Select category' : null,
                        onChanged: (v) => setS(() => category = v),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AppDropdown<String>(label: 'Priority', items: const ['Low', 'Medium', 'High'], value: priority, onChanged: (v) => setS(() => priority = v ?? 'Medium')),
                    ),
                  ]),
                  if (category != null) ...[
                    const SizedBox(height: 8),
                    IconText(Icons.forward_to_inbox_outlined, 'Goes to: ${app.ticketHandlerLabel(category!)}', color: AppColors.teal),
                  ],
                  const SizedBox(height: 14),
                  AppTextField(label: 'Describe the issue', controller: message, maxLines: 4, validator: (v) => (v == null || v.trim().length < 10) ? 'Please add more detail' : null),
                  const SizedBox(height: 20),
                  AppButton(
                    label: 'Submit ticket',
                    expand: true,
                    onPressed: () {
                      if (!formKey.currentState!.validate()) return;
                      final to = app.ticketHandlerLabel(category!);
                      app.createTicket(subject: subject.text.trim(), category: category!, priority: priority, message: message.text.trim());
                      Navigator.pop(ctx);
                      if (widget.manage) setState(() => _box = 'My tickets');
                      showAppSnack(context, 'Ticket sent to $to. You will be notified when they reply.');
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _conversation(BuildContext context, Ticket t) {
    final reply = TextEditingController();
    showAppSheet<void>(
      context,
      builder: (ctx) => Consumer<AppController>(
        builder: (ctx, app, _) {
          final handling = t.employeeId != app.me.id;
          final status = _statusLabel(t, handling: handling);
          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${t.id}  -  ${t.subject}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, runSpacing: 6, children: [
                      StatusBadge(label: status, color: _statusColor(t.status)),
                      StatusBadge(label: '${t.priority} priority', color: _priorityColor(t.priority)),
                      StatusBadge(label: t.category, color: AppColors.navy),
                    ]),
                    const SizedBox(height: 8),
                    if (handling)
                      IconText(Icons.person_outline, 'Raised by ${app.ticketRaiserName(t)}')
                    else
                      IconText(Icons.forward_to_inbox_outlined, 'Handled by ${app.ticketHandlerLabel(t.category)}'),
                    if (!handling && t.status == 'Waiting on you') ...[
                      const SizedBox(height: 8),
                      Text('Support needs more information from you. Reply below.', style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600, fontSize: 12.5)),
                    ],
                    if (handling && !t.isClosed) ...[
                      const SizedBox(height: 12),
                      _StatusActions(ticket: t),
                    ],
                  ]),
                ),
                const Divider(),
                Flexible(
                  child: t.messages.isEmpty
                      ? Padding(padding: EdgeInsets.all(24), child: Text('No messages yet.', style: TextStyle(color: AppColors.textSecondary)))
                      : ListView(
                          shrinkWrap: true,
                          padding: const EdgeInsets.all(16),
                          children: [
                            for (final m in t.messages) _Bubble(m),
                          ],
                        ),
                ),
                if (t.isClosed)
                  Padding(
                    padding: EdgeInsets.fromLTRB(20, 4, 20, 20),
                    child: Text('This ticket is closed.', style: TextStyle(color: AppColors.textSecondary)),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    child: Row(children: [
                      Expanded(
                        child: TextField(
                          controller: reply,
                          minLines: 1,
                          maxLines: 4,
                          decoration: InputDecoration(hintText: handling ? 'Reply to ${app.ticketRaiserName(t)}...' : 'Write a reply...'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        style: IconButton.styleFrom(backgroundColor: AppColors.navy, foregroundColor: AppColors.onNavy),
                        icon: const Icon(Icons.send_rounded, size: 20),
                        onPressed: () {
                          final text = reply.text.trim();
                          if (text.isEmpty) return;
                          app.replyTicket(t, text);
                          reply.clear();
                        },
                      ),
                    ]),
                  ),
                if (!handling && t.status == 'Resolved')
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: AppButton(
                      label: 'Close ticket',
                      icon: Icons.task_alt,
                      expand: true,
                      onPressed: () {
                        app.setTicketStatus(t, 'Closed');
                        showAppSnack(context, 'Ticket closed.');
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _ticketCard(BuildContext context, AppController app, Ticket t, {required bool handling}) {
    return AppCard(
      onTap: () => _conversation(context, t),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(t.id, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textSecondary, fontSize: 12.5))),
            StatusBadge(label: _statusLabel(t, handling: handling), color: _statusColor(t.status)),
          ]),
          const SizedBox(height: 6),
          Text(t.subject, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          const SizedBox(height: 4),
          Text(
            handling ? 'From ${app.ticketRaiserName(t)}' : 'To ${app.ticketHandlerLabel(t.category)}',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 14, runSpacing: 4, children: [
            IconText(Icons.category_outlined, t.category),
            IconText(Icons.flag_outlined, t.priority, color: _priorityColor(t.priority)),
            IconText(Icons.chat_bubble_outline, '${t.messages.length}'),
            IconText(Icons.schedule, Fmt.relative(t.created)),
          ]),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: 'Helpdesk',
      subtitle: widget.manage ? 'Tickets raised to you, and your own' : 'Raise a ticket to your manager, HR or admin',
      shimmer: ShimmerLayout.list,
      actions: [
        AppButton(label: 'New ticket', icon: Icons.add, compact: true, onPressed: () => _newTicket(context)),
        const SizedBox(width: 8),
      ],
      builder: (context) {
        final app = context.watch<AppController>();
        final inboxMode = widget.manage && _box == 'Inbox';
        final all = inboxMode ? app.ticketInbox : app.ticketsFor(app.me.id);
        int count(bool Function(Ticket) test) => all.where(test).length;
        bool waiting(Ticket t) => t.status == 'Open' || (inboxMode ? t.status == 'Assigned' : t.status == 'Waiting on you');
        bool active(Ticket t) => !t.isDone && !waiting(t);

        final list = !inboxMode
            ? all
            : switch (_filter) {
                'Waiting' => all.where(waiting).toList(),
                'Active' => all.where(active).toList(),
                'Done' => all.where((t) => t.isDone).toList(),
                _ => all,
              };

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.manage) ...[
              AppFilterChips<String>(
                options: const ['Inbox', 'My tickets'],
                selected: _box,
                labelOf: (o) => o == 'Inbox' ? 'Inbox (${app.ticketInbox.where((t) => !t.isDone).length})' : o,
                onSelected: (v) => setState(() => _box = v),
              ),
              const Gap(16),
            ],
            ResponsiveGrid(minTileWidth: 150, spacing: 12, children: [
              StatCard(label: inboxMode ? 'Needs reply' : 'Open', value: '${count(waiting)}', icon: Icons.mark_email_unread_outlined, color: AppColors.warning),
              StatCard(label: 'In progress', value: '${count(active)}', icon: Icons.autorenew, color: AppColors.info),
              StatCard(label: 'Resolved', value: '${count((t) => t.isDone)}', icon: Icons.task_alt, color: AppColors.success),
            ]),
            const Gap(20),
            SectionHeader(title: inboxMode ? 'Tickets raised to you' : 'My tickets'),
            if (inboxMode) ...[
              AppFilterChips<String>(
                options: const ['Waiting', 'Active', 'Done', 'All'],
                selected: _filter,
                onSelected: (v) => setState(() => _filter = v),
              ),
              const Gap(12),
            ],
            if (list.isEmpty)
              AppCard(
                child: inboxMode
                    ? const EmptyState(title: 'Nothing here', message: 'Tickets your team raises to you will show up here.', icon: Icons.inbox_outlined)
                    : EmptyState(title: 'No tickets', message: 'Raise a ticket and we will help you out.', icon: Icons.support_agent, actionLabel: 'New ticket', onAction: () => _newTicket(context)),
              )
            else
              ResponsiveGrid(minTileWidth: 440, spacing: 12, children: [
                for (final t in list) _ticketCard(context, app, t, handling: inboxMode),
              ]),
          ],
        );
      },
    );
  }
}

/// Status buttons for whoever handles the ticket.
class _StatusActions extends StatelessWidget {
  const _StatusActions({required this.ticket});

  final Ticket ticket;

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppController>();
    final t = ticket;
    Widget action(String label, IconData icon, String status, String done) => OutlinedButton.icon(
          icon: Icon(icon, size: 16),
          label: Text(label),
          style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
          onPressed: () {
            app.setTicketStatus(t, status);
            showAppSnack(context, done);
          },
        );

    return Wrap(spacing: 8, runSpacing: 8, children: [
      if (t.status == 'Open' || t.status == 'Assigned' || t.status == 'Waiting on you' || t.status == 'Resolved')
        action(t.status == 'Resolved' ? 'Reopen' : 'Start working', Icons.play_arrow_rounded, 'In Progress', 'Marked in progress.'),
      if (t.status != 'Waiting on you' && t.status != 'Resolved')
        action('Ask employee', Icons.help_outline, 'Waiting on you', 'Waiting for the employee to reply.'),
      if (t.status != 'Resolved')
        action('Resolve', Icons.task_alt, 'Resolved', 'Ticket resolved. The employee has been notified.'),
      action('Close', Icons.lock_outline, 'Closed', 'Ticket closed.'),
    ]);
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m);

  final TicketMessage m;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: m.fromMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 320),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: m.fromMe ? AppColors.navy : AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(m.fromMe ? 'You' : m.sender, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: m.fromMe ? AppColors.onNavy.withValues(alpha: 0.7) : AppColors.teal)),
            const SizedBox(height: 3),
            Text(m.text, style: TextStyle(color: m.fromMe ? AppColors.onNavy : AppColors.textPrimary)),
            const SizedBox(height: 4),
            Text(Fmt.relative(m.time), style: TextStyle(fontSize: 10.5, color: m.fromMe ? AppColors.onNavy.withValues(alpha: 0.55) : AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}
