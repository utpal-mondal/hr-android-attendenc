import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:office_management/core/utils/formatters.dart';
import 'package:office_management/core/widgets/date_range_dialog.dart';

void main() {
  test('slashes are added while typing digits', () {
    expect(DmyInputFormatter.format('01112026'), '01/11/2026');
    expect(DmyInputFormatter.format('011126'), '01/11/26');
    expect(DmyInputFormatter.format('011'), '01/1');
    expect(DmyInputFormatter.format('01'), '01');
    expect(DmyInputFormatter.format('0111202699'), '01/11/2026');
  });

  test('a typed slash closes a short day or month', () {
    expect(DmyInputFormatter.format('1/11/2026'), '1/11/2026');
    expect(DmyInputFormatter.format('1/1/26'), '1/1/26');
    expect(DmyInputFormatter.format('01/'), '01/');
    expect(DmyInputFormatter.format('01//11'), '01/11');
    expect(DmyInputFormatter.format('01/11/2026'), '01/11/2026');
  });

  test('day-first dates are read in all common forms', () {
    final nov1 = DateTime(2026, 11, 1);
    expect(parseDmy('01/11/2026'), nov1);
    expect(parseDmy('1/11/2026'), nov1);
    expect(parseDmy('01/11/26'), nov1);
    expect(parseDmy('1-11-26'), nov1);
    expect(parseDmy('01112026'), nov1);
    expect(parseDmy('011126'), nov1);
  });

  test('impossible or partial dates are rejected', () {
    expect(parseDmy('31/02/2026'), isNull);
    expect(parseDmy('01/13/2026'), isNull);
    expect(parseDmy('01/11/202'), isNull);
    expect(parseDmy('01/11'), isNull);
    expect(parseDmy(''), isNull);
  });

  test('dmy pads day and month', () {
    expect(Fmt.dmy(DateTime(2026, 1, 4)), '04/01/2026');
  });

  testWidgets('one-date dialog: typed digits get slashes and are applied', (tester) async {
    DateTime? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showTypedDateDialog(
            context,
            firstDate: DateTime(2025, 1, 1),
            lastDate: DateTime(2026, 12, 4),
            initial: DateTime(2026, 12, 4),
          ),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).controller!.text, '04/12/2026');

    await tester.enterText(field, '');
    await tester.enterText(field, '01112026');
    await tester.pump();
    expect(tester.widget<TextField>(field).controller!.text, '01/11/2026');

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(result, DateTime(2026, 11, 1));
  });

  testWidgets('one-date dialog: a date after the last one is refused', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showTypedDateDialog(context, firstDate: DateTime(2025, 1, 1), lastDate: DateTime(2026, 12, 4)),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '05/12/2026');
    await tester.tap(find.text('Apply'));
    await tester.pump();
    expect(find.text('Not after 04/12/2026'), findsOneWidget);
  });
}
