import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:inkbeat_studio/main.dart';

const List<Size> kSizes = <Size>[
  Size(360, 640),
  Size(1024, 600),
  Size(1280, 720),
  Size(1366, 768),
];

Future<void> pumpAt(
  WidgetTester tester,
  Size logical, {
  double textScale = 1.0,
  Brightness brightness = Brightness.dark,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = logical;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  await tester.pumpWidget(const InkBeatApp());
  await tester.pump();
}

void main() {
  for (final size in kSizes) {
    for (final scale in <double>[1.0, 2.0]) {
      for (final b in Brightness.values) {
        testWidgets('renders without overflow at ${size.width.toInt()}x${size.height.toInt()} '
            'text ${(scale * 100).toInt()}% ${b.name}', (tester) async {
          await pumpAt(tester, size, textScale: scale, brightness: b);
          expect(tester.takeException(), isNull);
          expect(find.text('InkBeat Promo Studio'), findsOneWidget);
          expect(find.byKey(const Key('licensesButton')), findsOneWidget);
        });
      }
    }
  }

  testWidgets('uses Ukrainian when the system language is Ukrainian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('uk', 'UA');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pumpAt(tester, const Size(1366, 768));
    expect(find.text('Локальна студія промороликів для музикантів'), findsOneWidget);
    expect(find.text('Ліцензії компонентів'), findsOneWidget);
  });

  testWidgets('uses English when the system language is English', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pumpAt(tester, const Size(1366, 768));
    expect(find.text('Local promo video studio for musicians'), findsOneWidget);
  });

  testWidgets('theme toggle switches brightness', (tester) async {
    await pumpAt(tester, const Size(1366, 768));
    BuildContext ctx = tester.element(find.byType(Scaffold));
    expect(Theme.of(ctx).brightness, Brightness.dark);
    await tester.tap(find.byKey(const Key('themeToggle')));
    await tester.pumpAndSettle();
    ctx = tester.element(find.byType(Scaffold));
    expect(Theme.of(ctx).brightness, Brightness.light);
  });

  testWidgets('licenses button opens the license page', (tester) async {
    await pumpAt(tester, const Size(1366, 768));
    await tester.ensureVisible(find.byKey(const Key('licensesButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('licensesButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(LicensePage), findsOneWidget);
  });

  testWidgets('interactive controls meet 48px touch target', (tester) async {
    await pumpAt(tester, const Size(360, 640));
    for (final key in <Key>[const Key('licensesButton'), const Key('themeToggle')]) {
      final box = tester.getSize(find.byKey(key));
      expect(box.width, greaterThanOrEqualTo(48), reason: '$key width');
      expect(box.height, greaterThanOrEqualTo(48), reason: '$key height');
    }
  });
}
