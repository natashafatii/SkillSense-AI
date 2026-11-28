import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/theme/app_typography.dart';
import 'package:skillsense_ai/widgets/sidebar_account_card.dart';
import 'package:skillsense_ai/widgets/workspace_rail_layout.dart';

void main() {
  for (final (role, accent) in const [
    ('recruiter', TypographyColors.recruiterAccent),
    ('candidate', TypographyColors.candidateAccent),
  ]) {
    testWidgets('$role account uses its workspace color on hover and focus', (
      tester,
    ) async {
      final previous = FocusManager.instance.highlightStrategy;
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() => FocusManager.instance.highlightStrategy = previous);
      var opens = 0;
      Widget preview(bool expanded) => MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: expanded ? 248 : 59,
              child: SidebarAccountCard(
                name: 'Maya Patel',
                email: 'maya.patel@example.com',
                accent: accent,
                expanded: expanded,
                avatar: (style) => Center(child: Text('MP', style: style)),
                onTap: () => opens++,
              ),
            ),
          ),
        ),
      );
      final card = find.byType(SidebarAccountCard);
      Color? background() => tester
          .widget<Material>(
            find.descendant(of: card, matching: find.byType(Material)).first,
          )
          .color;
      await tester.pumpWidget(preview(true));
      expect(background(), const Color(0xFFF8FAFF));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(card));
      await tester.pumpAndSettle();
      expect(background(), accent);
      expect(
        tester.widget<Text>(find.text('Maya Patel')).style?.color,
        Colors.white,
      );
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      expect(background(), const Color(0xFFF8FAFF));

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(background(), accent);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(opens, 1);

      await tester.pumpWidget(preview(false));
      await tester.pumpAndSettle();
      expect(find.text('maya.patel@example.com'), findsNothing);
      expect(tester.getSize(find.byType(InkWell)).width, 44);
      await tester.tap(find.byType(InkWell));
      expect(opens, 2);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the canvas slides while keeping its width during motion', (
    tester,
  ) async {
    const bodyKey = Key('body');
    const railKey = Key('rail');
    final widths = <double>[];
    final body = LayoutBuilder(
      builder: (_, constraints) {
        widths.add(constraints.maxWidth);
        return const SizedBox.expand(key: bodyKey);
      },
    );

    Widget workspace(bool expanded, {bool reduceMotion = false}) => MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: SizedBox.expand(
        child: WorkspaceRailLayout(
          expanded: expanded,
          expandedWidth: 280,
          rail: const SizedBox.expand(key: railKey),
          railColor: Colors.white,
          railBorderColor: Colors.grey,
          body: body,
        ),
      ),
    );

    await tester.pumpWidget(workspace(false));
    final fullWidth = tester.getSize(find.byKey(bodyKey)).width + 60;
    final bodyElement = tester.element(find.byKey(bodyKey));

    await tester.pumpWidget(workspace(true));
    await tester.pump(const Duration(milliseconds: 60));
    final openingLeft = tester.getTopLeft(find.byKey(bodyKey)).dx;
    expect(openingLeft, inExclusiveRange(60, 280));
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getTopLeft(find.byKey(bodyKey)).dx, greaterThan(openingLeft));
    expect(widths, [fullWidth - 60]);
    await tester.pumpAndSettle();
    expect(widths, [fullWidth - 60, fullWidth - 280]);
    expect(tester.getTopLeft(find.byKey(bodyKey)).dx, 280);

    await tester.pumpWidget(workspace(false));
    await tester.pump(const Duration(milliseconds: 60));
    expect(
      tester.getTopLeft(find.byKey(bodyKey)).dx,
      inExclusiveRange(60, 280),
    );
    await tester.pumpAndSettle();
    expect(widths, [fullWidth - 60, fullWidth - 280, fullWidth - 60]);
    expect(tester.getTopLeft(find.byKey(bodyKey)).dx, 60);
    expect(tester.element(find.byKey(bodyKey)), same(bodyElement));

    await tester.pumpWidget(workspace(true, reduceMotion: true));
    expect(tester.getTopLeft(find.byKey(bodyKey)).dx, 280);
    expect(tester.getSize(find.byKey(bodyKey)).width, fullWidth - 280);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
