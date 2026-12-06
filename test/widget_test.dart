import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:notepnp/Drawingscreen.dart';
import 'package:notepnp/Home.dart';
import 'package:notepnp/Spalshscreen.dart';
import 'package:notepnp/models/note.dart';
import 'package:notepnp/models/textnote.dart';
import 'package:notepnp/services/note_metadata_store.dart';
import 'package:notepnp/texteditor.dart';
import 'package:notepnp/theme/kitty_theme.dart';
import 'package:notepnp/utils/shape_assist.dart';
import 'package:notepnp/widgets/kitty_widgets.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('notepnp_test_');
    Hive.init(tempDir.path);
    Hive.registerAdapter(DrawingNoteAdapter());
    Hive.registerAdapter(TextNoteAdapter());
    await Hive.openBox<DrawingNote>(
      'drawing_notes_box',
      bytes: Uint8List(0),
    );
    await Hive.openBox<TextNote>(
      'text_note_box',
      bytes: Uint8List(0),
    );
    await Hive.openBox<dynamic>(
      NoteMetadataStore.boxName,
      bytes: Uint8List(0),
    );
  });

  tearDownAll(() async {
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('Homescreen renders all tabs and dark mode toggle works', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Homescreen()));

    expect(find.text('Handwriting'), findsOneWidget);
    expect(find.text('Text Notes'), findsOneWidget);
    expect(find.text('Study Tasks'), findsOneWidget);
    expect(find.text('No handwritten notes yet'), findsOneWidget);

    await tester.tap(find.text('Text Notes'));
    await tester.pumpAndSettle();
    expect(find.text('No text notes saved yet'), findsOneWidget);

    await tester.tap(find.text('Study Tasks'));
    await tester.pumpAndSettle();
    expect(find.text('No study tasks yet'), findsOneWidget);

    expect(NoteMetadataStore.isDarkMode(), isFalse);
    await tester.tap(find.byTooltip('Switch to dark mode'));
    await tester.pumpAndSettle();
    expect(NoteMetadataStore.isDarkMode(), isTrue);
  });

  test('NoteMetadataStore stores pins, tags, tasks, and plain text', () async {
    await NoteMetadataStore.togglePin('demo.json');
    expect(NoteMetadataStore.isPinned('demo.json'), isTrue);

    await NoteMetadataStore.setTags('demo.json', ['#exam', 'lecture', 'exam']);
    expect(NoteMetadataStore.getTags('demo.json'), ['exam', 'lecture']);

    await NoteMetadataStore.addTask(
      StudyTask(
        id: 't1',
        title: 'Revise Calculus',
        subject: 'Math',
        createdAt: DateTime.now(),
      ),
    );
    expect(NoteMetadataStore.getTasks().length, 1);

    final plain = NoteMetadataStore.extractPlainTextFromDeltaJson(
      '[{"insert":"Hello "},{"insert":"World\\n","attributes":{"bold":true}}]',
    );
    expect(plain, 'Hello World\n');

    expect(NoteMetadataStore.getPaperTemplate(null), PaperTemplate.blank);
    await NoteMetadataStore.setGridSize('demo.json', GridSize.large);
    expect(NoteMetadataStore.getGridSize('demo.json'), GridSize.large);

    const customBg = Color(0xFFFFFDF5);
    const customRuler = Color(0xFF3F51B5);
    await NoteMetadataStore.setPaperBgColor('demo.json', customBg);
    await NoteMetadataStore.setRulerColor('demo.json', customRuler);
    expect(NoteMetadataStore.getPaperBgColor('demo.json'), customBg);
    expect(NoteMetadataStore.getRulerColor('demo.json'), customRuler);

    await NoteMetadataStore.deleteMetadata('demo.json');
    expect(NoteMetadataStore.getGridSize('demo.json'), GridSize.medium);
    expect(NoteMetadataStore.getPaperBgColor('demo.json'), isNull);
    expect(NoteMetadataStore.getRulerColor('demo.json'), isNull);
  });

  testWidgets('Settings dialog omits default paper template', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Homescreen()));
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('Settings & Storage'), findsOneWidget);
    expect(find.text('Default Paper Template'), findsNothing);
    expect(find.text('Offline Storage Summary'), findsNothing);
  });

  testWidgets(
      'Drawingscreen opens Paper & Canvas Options from first toolbar template button',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: Drawingscreen()));

    expect(find.byTooltip('Hide toolbar'), findsNothing);
    expect(find.text('Blank'), findsNothing);
    expect(find.byTooltip('Paper & Canvas Options'), findsOneWidget);

    await tester.tap(find.byTooltip('Paper & Canvas Options'));
    await tester.pumpAndSettle();

    expect(find.text('Paper & Canvas Options'), findsOneWidget);
    expect(find.text('Blank'), findsOneWidget);
    expect(find.text('Ruled'), findsOneWidget);
    expect(find.text('Grid'), findsOneWidget);
    expect(find.text('Dotted'), findsOneWidget);
    expect(find.text('Grid Size'), findsNothing);
    expect(find.text('Background Color'), findsOneWidget);
    expect(find.text('Ruler Color'), findsOneWidget);

    await tester.tap(find.text('Grid'));
    await tester.pumpAndSettle();

    expect(find.text('Grid Size'), findsOneWidget);
    expect(find.text('Small'), findsOneWidget);
    expect(find.text('Medium'), findsOneWidget);
    expect(find.text('Large'), findsOneWidget);

    await tester.tap(find.text('Small'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Custom').first);
    await tester.pumpAndSettle();
    expect(find.text('Apply'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  test('NoteMetadataStore defaults to 8 recent colors and updates MRU', () async {
    final defaults = NoteMetadataStore.getRecentDrawingColors();
    expect(defaults.length, 8);
    expect(defaults, NoteMetadataStore.defaultRecentColors);

    const customColor = Color(0xFF123456);
    await NoteMetadataStore.recordRecentDrawingColor(customColor);
    final updated = NoteMetadataStore.getRecentDrawingColors();
    expect(updated.length, 8);
    expect(updated.first.toARGB32(), customColor.toARGB32());

    // Selecting an existing color moves it to front without duplicating.
    final secondDefault = NoteMetadataStore.defaultRecentColors[1];
    await NoteMetadataStore.recordRecentDrawingColor(secondDefault);
    final reordered = NoteMetadataStore.getRecentDrawingColors();
    expect(reordered.length, 8);
    expect(reordered.first.toARGB32(), secondDefault.toARGB32());
    expect(
      reordered.where((c) => c.toARGB32() == secondDefault.toARGB32()).length,
      1,
    );
  });

  test('ShapeAssist snaps lines, circles, triangles, rectangles, stars, and hearts', () {
    List<Offset> sampleSegment(Offset a, Offset b, int steps) => List.generate(
          steps,
          (i) => Offset.lerp(a, b, i / steps)!,
        );

    // 1. Line
    final rawLine = List.generate(
      20,
      (i) => Offset(20.0 + i * 10.0, 50.0 + (i.isEven ? 1.5 : -1.5)),
    );
    final snappedLine = ShapeAssist.snapShape(rawLine);
    expect(snappedLine.first, rawLine.first);
    expect(snappedLine.last, rawLine.last);
    for (final p in snappedLine) {
      expect((p.dy - 50.0).abs(), lessThan(2.5));
    }

    // 2. Circle
    final rawCircle = List.generate(48, (i) {
      final a = (2 * math.pi * i) / 47;
      final r = 60.0 + (i % 3 == 0 ? 2.0 : -1.0);
      return Offset(200 + r * math.cos(a), 200 + r * math.sin(a));
    });
    final snappedCircle = ShapeAssist.snapShape(rawCircle);
    expect(snappedCircle.length, 49);
    for (final p in snappedCircle) {
      final r = (p - const Offset(200, 200)).distance;
      expect(r, closeTo(60.0, 5.0));
    }

    // 3. Rectangle (and near-square)
    final rectCorners = [
      const Offset(50, 50),
      const Offset(170, 50),
      const Offset(170, 170),
      const Offset(50, 170),
    ];
    final rawRect = [
      ...sampleSegment(rectCorners[0], rectCorners[1], 12),
      ...sampleSegment(rectCorners[1], rectCorners[2], 12),
      ...sampleSegment(rectCorners[2], rectCorners[3], 12),
      ...sampleSegment(rectCorners[3], rectCorners[0], 12),
      rectCorners[0],
    ];
    final snappedRect = ShapeAssist.snapShape(rawRect);
    for (final corner in rectCorners) {
      expect(snappedRect.any((p) => (p - corner).distance < 2.0), isTrue);
    }

    // 4. Triangle
    final triCorners = [
      const Offset(150, 40),
      const Offset(230, 180),
      const Offset(70, 180),
    ];
    final rawTri = [
      ...sampleSegment(triCorners[0], triCorners[1], 15),
      ...sampleSegment(triCorners[1], triCorners[2], 15),
      ...sampleSegment(triCorners[2], triCorners[0], 15),
      triCorners[0],
    ];
    final snappedTri = ShapeAssist.snapShape(rawTri);
    for (final corner in triCorners) {
      expect(snappedTri.any((p) => (p - corner).distance < 10.0), isTrue);
    }

    // 5a. Outline 5-pointed Star
    final starCenter = const Offset(200, 200);
    final outlineVertices = List.generate(10, (i) {
      final r = i.isEven ? 90.0 : 36.0;
      final a = -math.pi / 2 + i * math.pi / 5;
      return Offset(starCenter.dx + r * math.cos(a), starCenter.dy + r * math.sin(a));
    });
    final rawOutlineStar = [
      for (int i = 0; i < 10; i++)
        ...sampleSegment(outlineVertices[i], outlineVertices[(i + 1) % 10], 8),
      outlineVertices[0],
    ];
    final snappedOutlineStar = ShapeAssist.snapShape(rawOutlineStar);
    // Should contain 5 outer tips near radius ~85-90 and 5 inner valleys near ~34-36.
    final starRadii = snappedOutlineStar.map((p) => (p - starCenter).distance);
    expect(starRadii.any((r) => r > 75), isTrue);
    expect(starRadii.any((r) => r < 42), isTrue);

    // 5b. Intersecting 5-stroke Pentagram Star
    final outerPent = List.generate(5, (i) {
      final a = -math.pi / 2 + (i * 2 * math.pi / 5);
      return Offset(starCenter.dx + 90 * math.cos(a), starCenter.dy + 90 * math.sin(a));
    });
    final pentSeq = [outerPent[0], outerPent[2], outerPent[4], outerPent[1], outerPent[3]];
    final rawPentagram = [
      for (int i = 0; i < 5; i++)
        ...sampleSegment(pentSeq[i], pentSeq[(i + 1) % 5], 12),
      pentSeq[0],
    ];
    final snappedPentagram = ShapeAssist.snapShape(rawPentagram);
    final pentRadii = snappedPentagram.map((p) => (p - starCenter).distance);
    expect(pentRadii.any((r) => r > 75), isTrue);
    expect(pentRadii.any((r) => r < 42), isTrue);

    // 6. Heart
    final rawHeart = List.generate(64, (i) {
      final t = (2 * math.pi * i) / 63;
      final s = math.sin(t);
      final x = 200 + 5 * (16 * s * s * s);
      final y = 200 -
          5 *
              (13 * math.cos(t) -
                  5 * math.cos(2 * t) -
                  2 * math.cos(3 * t) -
                  math.cos(4 * t));
      return Offset(x, y);
    });
    final snappedHeart = ShapeAssist.snapShape(rawHeart);
    expect(snappedHeart.length, greaterThan(50));
    // Verify cleft exists at top-center (center x has a point noticeably lower than minY).
    final minY = snappedHeart.map((p) => p.dy).reduce(math.min);
    final cleftPoint = snappedHeart.first;
    expect(cleftPoint.dy - minY, greaterThan(15.0));

    // 7. Open curve should remain unchanged
    final rawOpen = List.generate(
      20,
      (i) => Offset(20.0 + i * 10.0, 100.0 + 30.0 * math.sin(i * 0.5)),
    );
    expect(ShapeAssist.snapShape(rawOpen), rawOpen);
  });

  testWidgets(
      'Drawingscreen shows per-tool 3-level stroke widths only under selected tool, color popup, and hides top tool chips',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: Drawingscreen()));

    Future<void> tapVisible(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    // Pen is selected initially: Pen's 4 stroke widths visible, Highlighter & Eraser hidden.
    expect(find.byTooltip('Pen size: Thinnest'), findsOneWidget);
    expect(find.byTooltip('Pen size: Small'), findsOneWidget);
    expect(find.byTooltip('Pen size: Medium'), findsOneWidget);
    expect(find.byTooltip('Pen size: Large'), findsOneWidget);
    expect(find.byTooltip('Highlighter size: Small'), findsNothing);
    expect(find.byTooltip('Eraser size: Small'), findsNothing);

    // Select Pen Thinnest and Large
    await tapVisible(find.byTooltip('Pen size: Thinnest'));
    await tapVisible(find.byTooltip('Pen size: Large'));

    // Switch to Highlighter: Pen widths hidden, Highlighter 3 levels shown.
    await tapVisible(find.byTooltip('Highlighter'));
    expect(find.byTooltip('Pen size: Thinnest'), findsNothing);
    expect(find.byTooltip('Pen size: Large'), findsNothing);
    expect(find.byTooltip('Highlighter size: Small'), findsOneWidget);
    expect(find.byTooltip('Highlighter size: Medium'), findsOneWidget);
    expect(find.byTooltip('Highlighter size: Large'), findsOneWidget);
    expect(find.byTooltip('Eraser size: Small'), findsNothing);

    // Switch to Eraser: Highlighter widths hidden, no stroke widths shown for Eraser.
    await tapVisible(find.byTooltip('Eraser'));
    expect(find.byTooltip('Highlighter size: Small'), findsNothing);
    expect(find.byTooltip('Eraser size: Small'), findsNothing);
    expect(find.byTooltip('Eraser size: Medium'), findsNothing);
    expect(find.byTooltip('Eraser size: Large'), findsNothing);

    // Switch to Pan & Zoom: no stroke widths shown, and no top-of-screen tool chip.
    await tapVisible(find.byTooltip('Pan & Zoom'));
    expect(find.byTooltip('Pen size: Small'), findsNothing);
    expect(find.byTooltip('Highlighter size: Small'), findsNothing);
    expect(find.byTooltip('Eraser size: Small'), findsNothing);
    expect(find.text('Pan / Zoom'), findsNothing);

    // Toggle Shape Assist: no top-of-screen Shape Assist chip.
    await tapVisible(find.byTooltip('Shape Assist'));
    expect(find.text('Shape Assist'), findsNothing);

    // Open color icon popup: shows Recent Colors and Choose new color.
    await tapVisible(find.byTooltip('Color picker'));
    expect(find.text('Recent Colors'), findsOneWidget);
    expect(find.text('Choose new color'), findsOneWidget);

    // Tap Choose new color -> opens full color picker dialog.
    await tester.tap(find.text('Choose new color'));
    await tester.pumpAndSettle();
    expect(find.text('Select Color'), findsOneWidget);
    expect(find.text('Apply'), findsOneWidget);
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
  });

  testWidgets('KittyTheme and Kitty UI components render cleanly', (
    WidgetTester tester,
  ) async {
    final light = KittyTheme.light();
    expect(light.extension<KittyPalette>()?.primaryGinger, const Color(0xFFE99545));
    expect(light.scaffoldBackgroundColor, const Color(0xFFFFFAF4));

    await tester.pumpWidget(
      MaterialApp(
        theme: light,
        home: const Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                KittyAvatar(),
                KittyEmptyState(
                  title: 'Empty',
                  subtitle: 'Nothing here yet',
                ),
                KittySuccess(message: 'Saved'),
                KittyError(message: 'Something failed'),
                KittyAssistant(tip: 'Try Shape Assist!'),
                KittyLoading(message: 'Loading...'),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Empty'), findsOneWidget);
    expect(find.text('Saved'), findsOneWidget);
    expect(find.text('Something failed'), findsOneWidget);
    expect(find.text('Try Shape Assist!'), findsOneWidget);
    expect(find.text('Loading...'), findsOneWidget);
    expect(find.byType(KittyIllustration), findsNWidgets(6));
  });

  testWidgets(
      'Save drawing dialog allows selecting existing collection or creating a new collection',
      (WidgetTester tester) async {
    final box = Hive.box<DrawingNote>('drawing_notes_box');
    await box.add(
      DrawingNote(
        collection: 'Physics',
        title: 'Kinematics',
        fileName: 'kinematics.json',
        date: DateTime.now(),
      ),
    );
    await box.add(
      DrawingNote(
        collection: 'Math',
        title: 'Integrals',
        fileName: 'integrals.json',
        date: DateTime.now(),
      ),
    );

    await tester.pumpWidget(const MaterialApp(home: Drawingscreen()));
    await tester.tap(find.byTooltip('Save note'));
    await tester.pumpAndSettle();

    expect(find.text('Save Drawing'), findsOneWidget);
    expect(find.text('Collection / Notebook'), findsOneWidget);
    expect(find.text('New Collection Name'), findsNothing);

    // Open dropdown: existing collections and Create new collection are present.
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(find.text('Math'), findsWidgets);
    expect(find.text('Physics'), findsWidgets);
    expect(find.text('Create new collection'), findsOneWidget);

    // Choose Create new collection -> reveals New Collection Name field.
    await tester.tap(find.text('Create new collection'));
    await tester.pumpAndSettle();
    expect(find.text('New Collection Name'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await box.clear();
  });

  testWidgets('TextEditorContainer groups tool icons hidden until clicked at top of screen',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          FlutterQuillLocalizations.delegate,
        ],
        home: const TextEditorContainer(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('History'), findsOneWidget);
    expect(find.text('Text'), findsOneWidget);
    expect(find.text('Color'), findsOneWidget);
    expect(find.text('Lists & Align'), findsOneWidget);
    expect(find.text('Tools'), findsOneWidget);

    // Tool icons are hidden initially.
    expect(find.byType(QuillToolbarHistoryButton), findsNothing);
    expect(find.byType(QuillToolbarToggleStyleButton), findsNothing);
    expect(find.byType(QuillToolbarColorButton), findsNothing);
    expect(find.byType(QuillToolbarSearchButton), findsNothing);

    // Toolbar group sits near the top of the screen (above the editor).
    final historyPos = tester.getTopLeft(find.text('History'));
    final editorPos = tester.getTopLeft(find.byType(QuillEditor));
    expect(historyPos.dy, lessThan(editorPos.dy));

    // Clicking 'Text' reveals Text formatting icons and keeps other groups hidden.
    await tester.tap(find.text('Text'));
    await tester.pumpAndSettle();
    expect(find.byType(QuillToolbarToggleStyleButton), findsWidgets);
    expect(find.byType(QuillToolbarColorButton), findsNothing);

    // Clicking 'Color' switches to Color icons and hides Text icons.
    await tester.tap(find.text('Color'));
    await tester.pumpAndSettle();
    expect(find.byType(QuillToolbarColorButton), findsNWidgets(2));
    expect(find.byType(QuillToolbarToggleStyleButton), findsNothing);

    // Clicking 'Color' again hides all tool icons.
    await tester.tap(find.text('Color'));
    await tester.pumpAndSettle();
    expect(find.byType(QuillToolbarColorButton), findsNothing);
  });

  testWidgets('Spalshscreen omits offline student notebook subtitle', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: const Spalshscreen(),
        routes: {
          '/home': (_) => const Scaffold(body: Text('Home Route')),
        },
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Note P n P'), findsOneWidget);
    expect(find.text('Your Offline Student Notebook'), findsNothing);

    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
  });

  testWidgets('PinLockScreen unlocks to home on correct 4-digit PIN from Spalshscreen', (
    WidgetTester tester,
  ) async {
    await NoteMetadataStore.setPinCode('1234');
    try {
      await tester.pumpWidget(
        MaterialApp(
          initialRoute: '/',
          routes: {
            '/': (_) => const Spalshscreen(),
            '/home': (_) => const Scaffold(body: Text('Home Route')),
          },
        ),
      );

      await tester.pump(const Duration(milliseconds: 1800));
      await tester.pumpAndSettle();

      expect(find.text('Unlock Note P n P'), findsOneWidget);

      // Wrong 4-digit PIN shows error and stays on lock screen.
      for (final d in ['0', '0', '0', '0']) {
        await tester.tap(find.text(d));
      }
      await tester.pumpAndSettle();
      expect(find.text('Incorrect PIN. Try again.'), findsOneWidget);
      expect(find.text('Unlock Note P n P'), findsOneWidget);

      // Correct 4-digit PIN unlocks and navigates to /home.
      for (final d in ['1', '2', '3', '4']) {
        await tester.tap(find.text(d));
      }
      await tester.pumpAndSettle();
      expect(find.text('Home Route'), findsOneWidget);
      expect(find.text('Unlock Note P n P'), findsNothing);
    } finally {
      await NoteMetadataStore.setPinCode(null);
    }
  });
}
