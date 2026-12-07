import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkbeat_studio/main.dart';
import 'package:inkbeat_studio/src/editor/editor_model.dart';
import 'package:inkbeat_studio/src/editor/editor_screen.dart';
import 'package:inkbeat_studio/src/update/updater.dart';

import 'test_support.dart';

const List<Size> kSizes = <Size>[
  Size(360, 640),
  Size(1024, 600),
  Size(1280, 720),
  Size(1366, 768),
];

late Directory tmp;

Future<void> settleIo(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
  await tester.pump();
}

Finder inProjectList(String text) => find.descendant(of: find.byType(ListTile), matching: find.text(text));

Future<void> pumpUntilFound(WidgetTester tester, Finder finder, {int attempts = 300}) async {
  for (var i = 0; i < attempts && finder.evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> pumpUntilGone(WidgetTester tester, Finder finder, {int attempts = 300}) async {
  for (var i = 0; i < attempts && finder.evaluate().isNotEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> chooseAction(WidgetTester tester, String projectId, String action) async {
  await tester.tap(find.byKey(Key('projectMenu-$projectId')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key('action-$action')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<Fakes> pumpApp(
  WidgetTester tester,
  Size logical, {
  double textScale = 1.0,
  Brightness brightness = Brightness.dark,
  Future<void> Function(Fakes fakes)? seed,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = logical;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  final fakes = Fakes(tmp);
  if (seed != null) await tester.runAsync(() => seed(fakes));
  await tester.pumpWidget(InkBeatApp(services: fakes.services()));
  await settleIo(tester);
  return fakes;
}

void main() {
  setUp(() => tmp = Directory.systemTemp.createTempSync('inkbeat_widget_'));
  tearDown(() {
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } on FileSystemException {
      return;
    }
  });

  for (final size in kSizes) {
    for (final scale in <double>[1.0, 2.0]) {
      for (final b in Brightness.values) {
        testWidgets('projects screen without overflow at ${size.width.toInt()}x${size.height.toInt()} '
            'text ${(scale * 100).toInt()}% ${b.name}', (tester) async {
          await pumpApp(tester, size, textScale: scale, brightness: b);
          expect(tester.takeException(), isNull);
          expect(find.text('INKBEAT'), findsOneWidget);
          expect(find.byKey(const Key('newProjectButton')), findsOneWidget);
          expect(find.byKey(const Key('emptyProjects')), findsOneWidget);
        });
      }
    }
  }

  testWidgets('uses Ukrainian when the system language is Ukrainian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('uk', 'UA');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pumpApp(tester, const Size(1366, 768));
    expect(find.text('Проєкти'), findsOneWidget);
    expect(find.text('Новий проєкт'), findsOneWidget);
  });

  testWidgets('uses English when the system language is English', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pumpApp(tester, const Size(1366, 768));
    expect(find.text('Projects'), findsOneWidget);
  });

  testWidgets('theme toggle switches brightness', (tester) async {
    await pumpApp(tester, const Size(1366, 768));
    BuildContext ctx = tester.element(find.byType(Scaffold));
    expect(Theme.of(ctx).brightness, Brightness.dark);
    await tester.tap(find.byKey(const Key('themeToggle')));
    await tester.pumpAndSettle();
    ctx = tester.element(find.byType(Scaffold));
    expect(Theme.of(ctx).brightness, Brightness.light);
  });

  testWidgets('about screen opens and shows licenses', (tester) async {
    await pumpApp(tester, const Size(1366, 768));
    await tester.tap(find.byKey(const Key('aboutButton')));
    await tester.pumpAndSettle();
    expect(find.text('InkBeat Promo Studio'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('licensesButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('licensesButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(LicensePage), findsOneWidget);
  });

  testWidgets('creating a project opens the editor and lists it afterwards', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pumpApp(tester, const Size(1366, 768));
    await tester.tap(find.byKey(const Key('newProjectButton')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('newProjectTitle')), 'Night in the city');
    await tester.tap(find.byKey(const Key('createProjectButton')));
    await pumpUntilFound(tester, find.byType(EditorScreen));
    await tester.pumpAndSettle();
    expect(find.byType(EditorScreen), findsOneWidget);
    expect(find.byKey(const Key('timeline')), findsOneWidget);
    expect(find.byKey(const Key('template-cinematic')), findsOneWidget);
    final panel = find.descendant(of: find.byKey(const Key('editorScroll')), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.byKey(const Key('importAudio')), 200, scrollable: panel);
    expect(find.byKey(const Key('importAudio')), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('exportButton')), 200, scrollable: panel);
    final exportButton = tester.widget<ButtonStyleButton>(find.byKey(const Key('exportButton')));
    expect(exportButton.onPressed, isNull);
    await tester.tap(find.byKey(const Key('addTextLayer')));
    await tester.pump();
    expect(find.byKey(const Key('clip-text')), findsOneWidget);
    expect(find.byKey(const Key('undoButton')), findsOneWidget);
    await tester.tap(find.byKey(const Key('undoButton')));
    await tester.pump();
    expect(find.byKey(const Key('clip-text')), findsNothing);
    await tester.pageBack();
    await pumpUntilGone(tester, find.byType(EditorScreen));
    await pumpUntilFound(tester, inProjectList('Night in the city'));
    expect(inProjectList('Night in the city'), findsOneWidget);
  });

  testWidgets('search, archive, delete, rename and duplicate from the project menu', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    late String alpha;
    late String beta;
    await pumpApp(tester, const Size(1366, 768), seed: (f) async {
      alpha = (await f.store.create(title: 'Alpha')).id;
      beta = (await f.store.create(title: 'Beta')).id;
    });
    await pumpUntilFound(tester, inProjectList('Alpha'));
    expect(inProjectList('Beta'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('projectSearch')), 'alp');
    await tester.pump();
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsNothing);
    await tester.tap(find.byKey(const Key('clearSearch')));
    await tester.pump();
    expect(find.text('Beta'), findsOneWidget);

    await chooseAction(tester, alpha, 'archive');
    await pumpUntilGone(tester, inProjectList('Alpha'));
    await pumpUntilGone(tester, find.byKey(const Key('projectsBusy')));
    expect(find.text('Alpha'), findsNothing);
    expect(find.text('Archive · 1'), findsOneWidget);

    await tester.tap(find.text('Archive · 1'));
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsNothing);

    await chooseAction(tester, alpha, 'deleteForever');
    await tester.pumpAndSettle();
    expect(find.text('Delete the project permanently?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('deleteForeverConfirm')));
    await tester.pump();
    await pumpUntilFound(tester, find.byKey(const Key('emptyFiltered')));
    await pumpUntilGone(tester, find.byKey(const Key('projectsBusy')));
    expect(find.text('Alpha'), findsNothing);
    expect(find.text('The archive is empty.'), findsOneWidget);

    await tester.tap(find.text('Active · 1'));
    await tester.pumpAndSettle();
    await chooseAction(tester, beta, 'rename');
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('renameTitle')), 'Gamma');
    await tester.tap(find.byKey(const Key('renameConfirm')));
    await tester.pump();
    await pumpUntilFound(tester, inProjectList('Gamma'));
    await pumpUntilGone(tester, find.byKey(const Key('projectsBusy')));
    expect(inProjectList('Gamma'), findsOneWidget);

    await chooseAction(tester, beta, 'duplicate');
    await pumpUntilFound(tester, inProjectList('Gamma (copy)'));
    await pumpUntilGone(tester, find.byKey(const Key('projectsBusy')));
    expect(inProjectList('Gamma (copy)'), findsOneWidget);
    expect(find.text('Active · 2'), findsOneWidget);
  });

  testWidgets('update banner offers a newer version and remembers a skipped one', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    final fakes = await pumpApp(tester, const Size(1366, 768), seed: (f) async {
      f.release = ReleaseInfo(version: const SemVer(99, 0, 0), pageUrl: Uri.parse('https://github.com/'), notes: 'Better export');
    });
    await pumpUntilFound(tester, find.byKey(const Key('updateBanner')));
    expect(find.text('Version 99.0.0 is available'), findsOneWidget);

    await tester.tap(find.byKey(const Key('updateNow')));
    await tester.pumpAndSettle();
    expect(find.text('Better export'), findsOneWidget);
    expect(find.byKey(const Key('openReleasePage')), findsOneWidget);
    await tester.tap(find.text('Later').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('updateSkip')));
    await tester.pump();
    expect(find.byKey(const Key('updateBanner')), findsNothing);
    final file = File('${fakes.root.path}${Platform.pathSeparator}settings.json');
    String text = '';
    for (var i = 0; i < 300 && !text.contains('99.0.0'); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
      text = file.existsSync() ? file.readAsStringSync() : '';
    }
    expect(text, contains('"skippedVersion": "99.0.0"'));
  });

  testWidgets('settings screen switches the theme', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pumpApp(tester, const Size(1366, 768), brightness: Brightness.dark);
    await tester.tap(find.byKey(const Key('settingsButton')));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsWidgets);
    expect(find.byKey(const Key('checkUpdatesSwitch')), findsOneWidget);
    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.byKey(const Key('settingsScroll')))).brightness, Brightness.light);
  });

  testWidgets('interactive controls meet 48px touch target', (tester) async {
    await pumpApp(tester, const Size(360, 640));
    for (final key in <Key>[const Key('newProjectButton'), const Key('themeToggle'), const Key('aboutButton')]) {
      final box = tester.getSize(find.byKey(key));
      expect(box.width, greaterThanOrEqualTo(48), reason: '$key width');
      expect(box.height, greaterThanOrEqualTo(48), reason: '$key height');
    }
  });

  for (final size in <Size>[const Size(360, 640), const Size(1366, 768)]) {
    testWidgets('editor without audio renders at ${size.width.toInt()}x${size.height.toInt()} with 200% text',
        (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final fakes = Fakes(tmp);
      final services = fakes.services();
      final project = await tester.runAsync(() => services.store.create(title: 'Ніч у місті'));
      final model = EditorModel(
        store: services.store,
        project: project!,
        analyzer: services.analyzer,
        imageValidator: services.imageValidator,
      );
      await tester.pumpWidget(MaterialApp(home: EditorScreen(model: model)));
      await settleIo(tester);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('preview')), findsOneWidget);
      if (find.byKey(const Key('editorTabs')).evaluate().isNotEmpty) {
        Future<Finder> openTab(int i) async {
          await tester.tap(find.descendant(of: find.byKey(const Key('editorTabs')), matching: find.byType(Tab)).at(i));
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pump(const Duration(milliseconds: 400));
          return find.descendant(of: find.byKey(Key('editorTab$i')), matching: find.byType(Scrollable)).first;
        }

        await tester.scrollUntilVisible(find.byKey(const Key('addTextLayer')), 200, scrollable: await openTab(0));
        await tester.scrollUntilVisible(find.byKey(const Key('importAudio')), 200, scrollable: await openTab(2));
        expect(find.byKey(const Key('importAudio')), findsOneWidget);
        await tester.scrollUntilVisible(find.byKey(const Key('importCover')), 200, scrollable: await openTab(3));
        await tester.scrollUntilVisible(find.byKey(const Key('exportButton')), 200, scrollable: await openTab(4));
      } else {
        final editorScrollable =
            find.descendant(of: find.byKey(const Key('editorScroll')), matching: find.byType(Scrollable)).first;
        await tester.scrollUntilVisible(find.byKey(const Key('importAudio')), 200, scrollable: editorScrollable);
        expect(find.byKey(const Key('importAudio')), findsOneWidget);
        await tester.scrollUntilVisible(find.byKey(const Key('exportButton')), 200, scrollable: editorScrollable);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
