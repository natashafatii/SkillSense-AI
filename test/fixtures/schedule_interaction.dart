import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> chooseFutureScheduleTime(WidgetTester tester) async {
  final day = DateTime.now().add(const Duration(days: 2));
  final date = find.byKey(const Key('schedule-date'));
  await tester.ensureVisible(date);
  await tester.tap(date);
  await tester.pumpAndSettle();
  final dialog = find.byType(DatePickerDialog);
  await tester.tap(
    find.descendant(of: dialog, matching: find.byType(IconButton)).first,
  );
  await tester.pumpAndSettle();
  await tester.enterText(
    find.descendant(of: dialog, matching: find.byType(TextField)),
    '${day.month}/${day.day}/${day.year}',
  );
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
  final time = find.byKey(const Key('schedule-time'));
  await tester.ensureVisible(time);
  await tester.tap(time);
  await tester.pumpAndSettle();
  final picker = find.byType(TimePickerDialog);
  await tester.enterText(
    find.descendant(of: picker, matching: find.byType(TextField)).first,
    '10',
  );
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}
