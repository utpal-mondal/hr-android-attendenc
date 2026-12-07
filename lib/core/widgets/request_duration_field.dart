import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../utils/formatters.dart';
import 'app_fields.dart';

/// How long a leave / WFH request lasts.
enum RequestSpan { single, half, multiple }

/// The dates a [RequestDurationField] currently holds. For single and half
/// day requests [to] always equals [from], so callers can submit it as is.
class RequestDates {
  const RequestDates(this.span, this.from, this.to);
  final RequestSpan span;
  final DateTime? from;
  final DateTime? to;

  bool get isRange => span == RequestSpan.multiple;
  bool get isHalfDay => span == RequestSpan.half;

  /// Working days (Mon-Fri) covered, 0.5 for a half day, 0 when incomplete.
  double get workingDays => workingDaysExcept(const {});

  /// Working days covered that are not in [holidays] (date-only values),
  /// 0.5 for a half day on a working day, 0 when incomplete. This is what
  /// leave takes from the balance.
  double workingDaysExcept(Set<DateTime> holidays) {
    final f = from;
    if (f == null) return 0;
    final t = isRange ? to : f;
    if (t == null) return 0;
    var count = 0;
    for (var d = dateOnly(f); !d.isAfter(dateOnly(t)); d = DateTime(d.year, d.month, d.day + 1)) {
      if (d.weekday < DateTime.saturday && !holidays.contains(d)) count++;
    }
    if (isHalfDay) return count > 0 ? 0.5 : 0;
    return count.toDouble();
  }

  /// How many weekdays covered are holidays (so not counted).
  int holidaysIn(Set<DateTime> holidays) {
    final f = from;
    final t = isRange ? to : f;
    if (f == null || t == null) return 0;
    var count = 0;
    for (var d = dateOnly(f); !d.isAfter(dateOnly(t)); d = DateTime(d.year, d.month, d.day + 1)) {
      if (d.weekday < DateTime.saturday && holidays.contains(d)) count++;
    }
    return count;
  }
}

/// Duration picker shared by the leave and WFH request forms.
///
/// A segmented control picks the shape of the request: a single (or half)
/// day shows one "Date" field, multiple days reveals "From" and "To". A
/// summary underneath spells out exactly what will be requested, including
/// the working-day count and a warning when only weekend days are picked.
class RequestDurationField extends StatelessWidget {
  const RequestDurationField({
    super.key,
    required this.value,
    required this.onChanged,
    required this.firstDate,
    required this.lastDate,
    this.allowHalfDay = false,
    this.holidays = const {},
  });

  final RequestDates value;
  final ValueChanged<RequestDates> onChanged;
  final DateTime firstDate;
  final DateTime lastDate;
  final bool allowHalfDay;

  /// Holiday dates (date only): not counted, like weekends.
  final Set<DateTime> holidays;

  void _setSpan(RequestSpan span) {
    // Keep the chosen day when switching modes; a new range still needs an end.
    onChanged(RequestDates(span, value.from, span == RequestSpan.multiple ? null : value.from));
  }

  void _setFrom(DateTime d) {
    if (!value.isRange) return onChanged(RequestDates(value.span, d, d));
    final to = value.to;
    // A range must end after it starts; drop an end date that no longer fits.
    onChanged(RequestDates(value.span, d, to != null && to.isAfter(d) ? to : null));
  }

  @override
  Widget build(BuildContext context) {
    final from = value.from;
    final dayAfterFrom = from == null ? firstDate : DateTime(from.year, from.month, from.day + 1);

    final Widget dates = value.isRange
        ? Row(
            key: const ValueKey('range'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: DateSelector(label: 'From', value: from, firstDate: firstDate, lastDate: lastDate, onChanged: _setFrom),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(8, 40, 8, 0),
                child: Icon(Icons.arrow_forward_rounded, size: 18, color: AppColors.textSecondary),
              ),
              Expanded(
                child: DateSelector(
                  label: 'To',
                  value: value.to,
                  firstDate: dayAfterFrom.isAfter(lastDate) ? lastDate : dayAfterFrom,
                  lastDate: lastDate,
                  onChanged: (d) => onChanged(RequestDates(value.span, from, d)),
                ),
              ),
            ],
          )
        : KeyedSubtree(
            key: const ValueKey('single'),
            child: DateSelector(label: 'Date', value: from, firstDate: firstDate, lastDate: lastDate, onChanged: _setFrom),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Duration', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, c) {
          // Icons only when every segment has room for one (not on small phones).
          final roomy = c.maxWidth >= (allowHalfDay ? 440 : 300);
          Widget? icon(IconData i) => roomy ? Icon(i, size: 18) : null;
          return SizedBox(
            width: double.infinity,
            child: SegmentedButton<RequestSpan>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: RequestSpan.single, label: const Text('Single day'), icon: icon(Icons.today_outlined)),
                if (allowHalfDay) ButtonSegment(value: RequestSpan.half, label: const Text('Half day'), icon: icon(Icons.timelapse_rounded)),
                ButtonSegment(value: RequestSpan.multiple, label: const Text('Multiple days'), icon: icon(Icons.date_range_outlined)),
              ],
              selected: {value.span},
              onSelectionChanged: (s) => _setSpan(s.first),
            ),
          );
        }),
        const SizedBox(height: 16),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            layoutBuilder: (current, previous) => current ?? const SizedBox.shrink(),
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(position: Tween(begin: const Offset(0, -0.08), end: Offset.zero).animate(anim), child: child),
            ),
            child: dates,
          ),
        ),
        if (from != null) _Summary(value: value, holidays: holidays),
      ],
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.value, this.holidays = const {}});
  final RequestDates value;
  final Set<DateTime> holidays;

  @override
  Widget build(BuildContext context) {
    final from = value.from!;
    final to = value.to;
    String day(DateTime d) => '${Fmt.weekday(d)}, ${Fmt.date(d)}';
    final days = value.workingDaysExcept(holidays);
    final skipped = value.holidaysIn(holidays);
    final dayText = '${days % 1 == 0 ? days.toInt() : days} working day${days == 1 ? '' : 's'}';
    final excluded = skipped == 0 ? 'weekends excluded' : 'weekends and $skipped holiday${skipped == 1 ? '' : 's'} excluded';

    final (IconData icon, Color color, String text) = switch (value.span) {
      RequestSpan.multiple when to == null => (Icons.event_outlined, AppColors.textSecondary, 'Starts ${day(from)}. Now pick the last day.'),
      RequestSpan.multiple when days == 0 => (Icons.warning_amber_rounded, AppColors.warning, 'This range only covers weekends or holidays.'),
      RequestSpan.multiple => (Icons.event_available_outlined, AppColors.teal, '${Fmt.dateShort(from)} - ${Fmt.date(to!)}  ·  $dayText ($excluded)'),
      _ when from.weekday >= DateTime.saturday => (Icons.warning_amber_rounded, AppColors.warning, '${day(from)} is a weekend.'),
      _ when holidays.contains(dateOnly(from)) => (Icons.celebration_outlined, AppColors.warning, '${day(from)} is a holiday, so there is nothing to apply for.'),
      RequestSpan.half => (Icons.event_available_outlined, AppColors.teal, 'Half day on ${day(from)}'),
      RequestSpan.single => (Icons.event_available_outlined, AppColors.teal, '${day(from)}  ·  1 working day'),
    };
    return _box(icon, color, text);
  }

  Widget _box(IconData icon, Color color, String text) => Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5))),
        ]),
      );
}
