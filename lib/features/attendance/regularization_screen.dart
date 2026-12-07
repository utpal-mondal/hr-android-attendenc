import 'package:office_management/core/common.dart';

/// Which recorded time(s) the request corrects.
enum _Fix {
  checkIn('Check-in only'),
  checkOut('Check-out only'),
  both('Both');

  const _Fix(this.label);
  final String label;
}

/// What will be sent ([sendIn] / [sendOut], null = keep the recorded time)
/// and the resulting day ([effIn] / [effOut]). [error] when it cannot be sent.
class _Request {
  const _Request({this.sendIn, this.sendOut, this.effIn, this.effOut, this.error});
  final DateTime? sendIn;
  final DateTime? sendOut;
  final DateTime? effIn;
  final DateTime? effOut;
  final String? error;
}

class RegularizationScreen extends StatefulWidget {
  const RegularizationScreen({super.key, this.initialDate});
  final String? initialDate;

  @override
  State<RegularizationScreen> createState() => _RegularizationScreenState();
}

class _RegularizationScreenState extends State<RegularizationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _reason = TextEditingController();
  DateTime? _date;
  TimeOfDay? _in;
  TimeOfDay? _out;
  _Fix _fix = _Fix.both;
  bool _attachment = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialDate == null ? null : DateTime.tryParse(widget.initialDate!);
    _prefill(initial);
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Attendance? _record(AppController app) => _date == null ? null : app.recordOn(app.me.id, _date!);

  /// Fills the times for [day]: the times already recorded for that day, and
  /// the employee's shift start / end for whatever is missing. Picks the
  /// likely fix: a missed check-out -> "Check-out only", no punch -> "Both".
  void _prefill(DateTime? day) {
    final app = context.read<AppController>();
    final d = day == null ? null : dateOnly(day);
    final shift = app.shiftWindow(app.me.id, d ?? DateTime.now());
    final rec = d == null ? null : app.recordOn(app.me.id, d);
    _date = d;
    _in = TimeOfDay.fromDateTime(rec?.checkIn ?? shift.start);
    _out = TimeOfDay.fromDateTime(rec?.checkOut ?? shift.end);
    _fix = rec?.checkIn != null && rec?.checkOut == null && !(rec?.isOpenSession ?? false) ? _Fix.checkOut : _Fix.both;
  }

  /// The request for the current form. A check-out at or before the check-in
  /// is read as the next morning only for a night shift.
  _Request? _requested(AppController app) {
    final d = _date;
    if (d == null) return null;
    final rec = _record(app);
    DateTime at(TimeOfDay t) => DateTime(d.year, d.month, d.day, t.hour, t.minute);

    final sendIn = _fix != _Fix.checkOut && _in != null ? at(_in!) : null;
    var sendOut = _fix != _Fix.checkIn && _out != null ? at(_out!) : null;
    final effIn = sendIn ?? rec?.checkIn;

    if (sendOut != null && effIn == null) {
      return const _Request(error: 'No check-in is recorded for this day. Choose "Both" and enter the check-in time too.');
    }
    if (sendOut != null && effIn != null && !sendOut.isAfter(effIn)) {
      final w = app.shiftWindow(app.me.id, d);
      if (w.end.day == w.start.day) {
        return _Request(error: _fix == _Fix.checkOut ? 'Check-out must be after your recorded check-in (${Fmt.time(effIn)}).' : 'Check-out time must be after check-in time.');
      }
      sendOut = sendOut.add(const Duration(days: 1)); // night shift
    }
    final effOut = sendOut ?? rec?.checkOut;
    if (sendIn != null && sendOut == null && effOut != null && !effOut.isAfter(sendIn)) {
      return _Request(error: 'Check-in must be before your recorded check-out (${Fmt.time(effOut)}).');
    }
    return _Request(sendIn: sendIn, sendOut: sendOut, effIn: effIn, effOut: effOut);
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final app = context.read<AppController>();
    final req = _requested(app);
    if (req == null || req.error != null) {
      showAppSnack(context, req?.error ?? 'Select the date to correct.', error: true);
      return;
    }
    if (app.pendingRegularizationOn(_date!) != null) {
      showAppSnack(context, 'You already have a pending request for this date.', error: true);
      return;
    }
    setState(() => _busy = true);
    final ok = await app.submitRegularization(
      date: _date!,
      checkIn: req.sendIn,
      checkOut: req.sendOut,
      reason: _reason.text.trim(),
      attachment: _attachment,
    );
    if (!mounted) return;
    if (!ok) {
      setState(() => _busy = false);
      return; // error already shown
    }
    setState(() {
      _busy = false;
      _prefill(null);
      _attachment = false;
      _reason.clear();
    });
    _formKey.currentState?.reset();
    showAppSnack(context, 'Regularization submitted and pending approval.');
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: 'Attendance Regularization',
      subtitle: 'Correct a missed or incorrect check-in / check-out',
      builder: (context) {
        final app = context.watch<AppController>();
        final history = app.regularizationsFor(app.me.id);
        final today = dateOnly(DateTime.now());
        final pending = _date == null ? null : app.pendingRegularizationOn(_date!);
        final rec = _record(app);
        final req = _requested(app);
        // "Check-out only" needs a recorded check-in to keep.
        final options = [_Fix.checkIn, if (_date == null || rec?.checkIn != null) _Fix.checkOut, _Fix.both];
        if (!options.contains(_fix)) _fix = _Fix.both;

        final inField = TimeSelector(label: 'Check-in', value: _in, onChanged: (t) => setState(() => _in = t));
        final outField = TimeSelector(label: 'Check-out', value: _out, onChanged: (t) => setState(() => _out = t));

        final form = AppCard(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('New request', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const Gap(16),
                DateSelector(
                  label: 'Date to correct',
                  value: _date,
                  firstDate: DateTime(today.year, today.month - 3, 1),
                  lastDate: today,
                  onChanged: (d) => setState(() => _prefill(d)),
                ),
                if (_date != null) ...[
                  const Gap(14),
                  _DayInfo(date: _date!, requested: req),
                ],
                const Gap(14),
                const Text('What needs correcting?', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                const Gap(8),
                AppFilterChips<_Fix>(
                  options: options,
                  selected: _fix,
                  labelOf: (f) => f.label,
                  onSelected: (f) => setState(() => _fix = f),
                ),
                const Gap(14),
                switch (_fix) {
                  _Fix.checkIn => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      inField,
                      const Gap(6),
                      IconText(Icons.lock_clock_outlined,
                          rec?.checkOut == null ? 'Check-out stays as it is' : 'Check-out stays ${Fmt.time(rec!.checkOut)}'),
                    ]),
                  _Fix.checkOut => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      outField,
                      const Gap(6),
                      IconText(Icons.lock_clock_outlined, 'Check-in stays ${Fmt.time(rec?.checkIn)}'),
                    ]),
                  _Fix.both => Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: inField),
                        const SizedBox(width: 12),
                        Expanded(child: outField),
                      ],
                    ),
                },
                if (req?.error != null) ...[
                  const Gap(8),
                  IconText(Icons.error_outline, req!.error!, color: AppColors.danger),
                ],
                const Gap(14),
                AppTextField(
                  label: 'Reason',
                  controller: _reason,
                  hint: 'Explain why the correction is needed',
                  maxLines: 3,
                  validator: (v) => (v == null || v.trim().length < 10) ? 'Please enter at least 10 characters' : null,
                ),
                const Gap(14),
                OutlinedButton.icon(
                  onPressed: () => setState(() => _attachment = !_attachment),
                  icon: Icon(_attachment ? Icons.check_circle : Icons.attach_file, size: 18),
                  label: Text(_attachment ? 'proof_screenshot.png attached (tap to remove)' : 'Attach supporting document'),
                  style: OutlinedButton.styleFrom(foregroundColor: _attachment ? AppColors.success : AppColors.navy, minimumSize: const Size(0, 46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                ),
                if (pending != null) ...[
                  const Gap(14),
                  IconText(Icons.info_outline,
                      'A request for this date (${pending.describe(Fmt.time)}) is already pending approval.',
                      color: AppColors.warning),
                ],
                const Gap(20),
                AppButton(label: 'Submit request', expand: true, loading: _busy, onPressed: pending == null ? _submit : null),
              ],
            ),
          ),
        );

        final list = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader(title: 'My requests'),
            if (history.isEmpty)
              const AppCard(child: EmptyState(title: 'No requests yet', message: 'Submitted corrections will show up here.', icon: Icons.edit_calendar_outlined))
            else
              for (final r in history)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _RequestCard(r: r),
                ),
          ],
        );
        return TwoColumn(left: form, right: list, leftFlex: 1, rightFlex: 1);
      },
    );
  }
}

/// Shift, what was recorded, and what the request will change, for the
/// selected day.
class _DayInfo extends StatelessWidget {
  const _DayInfo({required this.date, required this.requested});
  final DateTime date;
  final _Request? requested;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final me = app.me.id;
    final shift = app.shiftFor(me);
    final window = app.shiftWindow(me, date);
    final rec = app.recordOn(me, date);
    final wfh = app.isWfhDay(me, date);
    final req = requested;
    final effIn = req?.error == null ? req?.effIn : null;
    final effOut = req?.effOut;

    final recorded = rec == null || rec.checkIn == null
        ? 'No check-in recorded'
        : 'In ${Fmt.time(rec.checkIn)}  ·  Out ${rec.checkOut == null ? (rec.isOpenSession ? 'working' : 'missed') : Fmt.time(rec.checkOut)}'
            '${rec.checkOut == null ? '' : '  ·  ${Fmt.duration(rec.worked)}'}';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.teal.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconText(Icons.schedule,
              'Shift: ${shift.name}  ·  ${Fmt.time(window.start)} - ${Fmt.time(window.end)}'
              '${shift.graceMinutes > 0 ? '  (${shift.graceMinutes} min grace)' : ''}'),
          const Gap(6),
          Row(children: [
            Expanded(child: IconText(Icons.history, 'Recorded: $recorded')),
            if (rec != null) attendanceBadge(rec.status),
          ]),
          if (effIn != null) ...[
            const Gap(6),
            Row(children: [
              Expanded(
                child: IconText(
                    Icons.timer_outlined,
                    effOut == null
                        ? 'After correction: in ${Fmt.time(effIn)}, no check-out${wfh ? '  ·  WFH day' : ''}'
                        : 'After correction: ${Fmt.time(effIn)} - ${Fmt.time(effOut)}  ·  ${Fmt.duration(effOut.difference(effIn))}${wfh ? '  ·  WFH day' : ''}',
                    color: AppColors.teal),
              ),
              Text('Will be ', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
              attendanceBadge(app.punchStatus(me, date, effIn)),
            ]),
          ],
        ],
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({required this.r});
  final RegularizationRequest r;

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppController>();
    final i = r.requestedIn, o = r.requestedOut;
    final total = i != null && o != null ? o.difference(i) : null;
    final shift = app.shiftWindow(r.employeeId, r.date);
    final what = i != null && o != null ? 'Check-in & check-out' : (i != null ? 'Check-in only' : 'Check-out only');
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(Fmt.fullDate(r.date), style: const TextStyle(fontWeight: FontWeight.w700))),
            requestBadge(r.status),
          ]),
          Gap(6),
          Text(
            '${r.describe(Fmt.time)}${total == null ? '' : '   (${Fmt.duration(total.isNegative ? Duration.zero : total)})'}',
            style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.teal),
          ),
          Gap(6),
          Text(r.reason, style: TextStyle(fontSize: 13.5)),
          Gap(6),
          Wrap(spacing: 14, runSpacing: 4, children: [
            IconText(Icons.edit_outlined, what),
            IconText(Icons.schedule, 'Shift ${Fmt.time(shift.start)} - ${Fmt.time(shift.end)}'),
            IconText(Icons.event_note_outlined, 'Applied ${Fmt.dateShort(r.appliedOn)}'),
            if (r.hasAttachment) IconText(Icons.attach_file, 'Attachment'),
          ]),
        ],
      ),
    );
  }
}
