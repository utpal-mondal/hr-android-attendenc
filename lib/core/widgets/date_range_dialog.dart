import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import '../utils/formatters.dart';
import 'app_button.dart';

/// Formats a date as it is typed, day first: "01112026" -> "01/11/2026".
///
/// Day and month close by themselves after 2 digits; a "/" typed early
/// closes them too, so "1/11/26" stays as typed. Only digits and "/" are
/// kept, and the year takes at most 4 digits.
class DmyInputFormatter extends TextInputFormatter {
  const DmyInputFormatter();

  static String format(String raw) {
    final out = StringBuffer();
    var segment = 0; // 0 day, 1 month, 2 year
    var len = 0; // digits in the current segment
    for (final ch in raw.split('')) {
      if (ch == '/' || ch == '-' || ch == '.') {
        if (len > 0 && segment < 2) {
          out.write('/');
          segment++;
          len = 0;
        }
      } else if (RegExp(r'\d').hasMatch(ch)) {
        if (segment < 2 && len == 2) {
          out.write('/');
          segment++;
          len = 0;
        }
        if (segment == 2 && len == 4) break;
        out.write(ch);
        len++;
      }
    }
    return out.toString();
  }

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = format(newValue.text);
    var offset = text.length;
    final cursor = newValue.selection.end;
    if (cursor >= 0 && cursor < newValue.text.length) {
      // Keep the cursor after the same number of digits as before.
      final digitsBefore = newValue.text.substring(0, cursor).replaceAll(RegExp(r'\D'), '').length;
      var seen = 0;
      offset = 0;
      while (offset < text.length && seen < digitsBefore) {
        if (RegExp(r'\d').hasMatch(text[offset])) seen++;
        offset++;
      }
    }
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: offset));
  }
}

/// Asks for a date range by typing dd/mm/yyyy (slashes are added while
/// typing) or by picking it on the calendar.
Future<DateTimeRange?> showTypedDateRangeDialog(
  BuildContext context, {
  required DateTime firstDate,
  required DateTime lastDate,
  DateTimeRange? initial,
  String title = 'Select period',
}) {
  return showDialog<DateTimeRange>(
    context: context,
    builder: (_) => _TypedDateRangeDialog(firstDate: firstDate, lastDate: lastDate, initial: initial, title: title, single: false),
  );
}

/// Asks for one date by typing dd/mm/yyyy (slashes are added while typing)
/// or by picking it on the calendar.
Future<DateTime?> showTypedDateDialog(
  BuildContext context, {
  required DateTime firstDate,
  required DateTime lastDate,
  DateTime? initial,
  String title = 'Select date',
}) async {
  final r = await showDialog<DateTimeRange>(
    context: context,
    builder: (_) => _TypedDateRangeDialog(
      firstDate: firstDate,
      lastDate: lastDate,
      initial: initial == null ? null : DateTimeRange(start: initial, end: initial),
      title: title,
      single: true,
    ),
  );
  return r?.start;
}

class _TypedDateRangeDialog extends StatefulWidget {
  const _TypedDateRangeDialog({required this.firstDate, required this.lastDate, required this.title, required this.single, this.initial});

  final DateTime firstDate;
  final DateTime lastDate;
  final DateTimeRange? initial;
  final String title;

  /// One date (a "Date" field only) instead of From / To.
  final bool single;

  @override
  State<_TypedDateRangeDialog> createState() => _TypedDateRangeDialogState();
}

class _TypedDateRangeDialogState extends State<_TypedDateRangeDialog> {
  late final _from = TextEditingController(text: widget.initial == null ? '' : Fmt.dmy(widget.initial!.start));
  late final _to = TextEditingController(text: widget.initial == null ? '' : Fmt.dmy(widget.initial!.end));
  final _toFocus = FocusNode();
  String? _fromError;
  String? _toError;

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    _toFocus.dispose();
    super.dispose();
  }

  /// Error for one field, or null when it holds a usable date.
  String? _check(String text) {
    if (text.trim().isEmpty) return 'Enter a date';
    final d = parseDmy(text);
    if (d == null) return 'Use dd/mm/yyyy, e.g. ${Fmt.dmy(widget.lastDate)}';
    if (d.isBefore(widget.firstDate)) return 'Not before ${Fmt.dmy(widget.firstDate)}';
    if (d.isAfter(widget.lastDate)) return 'Not after ${Fmt.dmy(widget.lastDate)}';
    return null;
  }

  void _apply() {
    if (widget.single) {
      final error = _check(_from.text);
      if (error == null) {
        final d = parseDmy(_from.text)!;
        Navigator.pop(context, DateTimeRange(start: d, end: d));
      } else {
        setState(() => _fromError = error);
      }
      return;
    }
    var fromError = _check(_from.text);
    var toError = _check(_to.text);
    if (fromError == null && toError == null) {
      final start = parseDmy(_from.text)!;
      final end = parseDmy(_to.text)!;
      if (end.isBefore(start)) {
        toError = 'Must be on or after the From date';
      } else {
        Navigator.pop(context, DateTimeRange(start: start, end: end));
        return;
      }
    }
    setState(() {
      _fromError = fromError;
      _toError = toError;
    });
  }

  Future<void> _pickOnCalendar() async {
    if (widget.single) {
      var initial = parseDmy(_from.text) ?? widget.initial?.start ?? widget.lastDate;
      if (initial.isBefore(widget.firstDate)) initial = widget.firstDate;
      if (initial.isAfter(widget.lastDate)) initial = widget.lastDate;
      final picked = await showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: widget.firstDate,
        lastDate: widget.lastDate,
        initialEntryMode: DatePickerEntryMode.calendarOnly,
        helpText: widget.title,
        locale: const Locale('en', 'GB'),
      );
      if (picked == null || !mounted) return;
      final d = dateOnly(picked);
      Navigator.pop(context, DateTimeRange(start: d, end: d));
      return;
    }
    final start = parseDmy(_from.text);
    final end = parseDmy(_to.text);
    DateTimeRange? initial = widget.initial;
    if (start != null && end != null && !end.isBefore(start) &&
        !start.isBefore(widget.firstDate) && !end.isAfter(widget.lastDate)) {
      initial = DateTimeRange(start: start, end: end);
    }
    final picked = await showDateRangePicker(
      context: context,
      firstDate: widget.firstDate,
      lastDate: widget.lastDate,
      initialDateRange: initial,
      initialEntryMode: DatePickerEntryMode.calendarOnly,
      helpText: widget.title,
      locale: const Locale('en', 'GB'),
    );
    if (picked == null || !mounted) return;
    Navigator.pop(context, DateTimeRange(start: dateOnly(picked.start), end: dateOnly(picked.end)));
  }

  Widget _field(String label, TextEditingController c, String? error,
      {FocusNode? focus, bool autofocus = false, required ValueChanged<String> onChanged, TextInputAction? action, VoidCallback? onDone}) {
    return TextField(
      controller: c,
      focusNode: focus,
      autofocus: autofocus,
      keyboardType: TextInputType.datetime,
      textInputAction: action,
      inputFormatters: const [DmyInputFormatter()],
      decoration: InputDecoration(
        labelText: label,
        hintText: 'dd/mm/yyyy',
        errorText: error,
        prefixIcon: const Icon(Icons.event_outlined),
        border: const OutlineInputBorder(),
      ),
      onChanged: onChanged,
      onSubmitted: (_) => onDone?.call(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Type ${widget.single ? 'the date' : 'dates'} as dd/mm/yyyy, e.g. 01112026 or 1/11/26.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
            const SizedBox(height: 16),
            if (widget.single)
              _field('Date', _from, _fromError,
                  autofocus: true,
                  action: TextInputAction.done,
                  onDone: _apply,
                  onChanged: (_) {
                    if (_fromError != null) setState(() => _fromError = null);
                  })
            else ...[
              _field('From', _from, _fromError,
                  autofocus: true,
                  action: TextInputAction.next,
                  onDone: _toFocus.requestFocus,
                  onChanged: (v) {
                    if (_fromError != null) setState(() => _fromError = null);
                    // A full date was typed: go on to the To field.
                    if (v.length == 10 && parseDmy(v) != null) _toFocus.requestFocus();
                  }),
              const SizedBox(height: 12),
              _field('To', _to, _toError,
                  focus: _toFocus,
                  action: TextInputAction.done,
                  onDone: _apply,
                  onChanged: (_) {
                    if (_toError != null) setState(() => _toError = null);
                  }),
            ],
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _pickOnCalendar,
                icon: const Icon(Icons.calendar_month_outlined, size: 18),
                label: const Text('Pick on calendar'),
              ),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        AppButton(label: 'Cancel', type: AppButtonType.secondary, compact: true, onPressed: () => Navigator.pop(context)),
        AppButton(label: 'Apply', compact: true, onPressed: _apply),
      ],
    );
  }
}
