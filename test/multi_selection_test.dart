import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:notepnp/Home.dart';
import 'package:notepnp/listview.dart';
import 'package:notepnp/listview2.dart';
import 'package:notepnp/models/note.dart';
import 'package:notepnp/models/textnote.dart';
import 'package:notepnp/services/note_metadata_store.dart';
import 'package:notepnp/theme/kitty_theme.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = await Directory.systemTemp.createTemp('notepnp_multi_test_');
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (call) async {
      return tempDir.path;
    });
    Hive.init(tempDir.path);
    if (!Hive.isAdapterRegistered(0)) {
      Hive.registerAdapter(DrawingNoteAdapter());
    }
    if (!Hive.isAdapterRegistered(1)) {
      Hive.registerAdapter(TextNoteAdapter());
    }
    if (!Hive.isBoxOpen('drawing_notes_box')) {
      await Hive.openBox<DrawingNote>(
        'drawing_notes_box',
        bytes: Uint8List(0),
      );
    }
    if (!Hive.isBoxOpen('text_note_box')) {
      await Hive.openBox<TextNote>(
        'text_note_box',
        bytes: Uint8List(0),
      );
    }
    if (!Hive.isBoxOpen(NoteMetadataStore.boxName)) {
      await Hive.openBox<dynamic>(
        NoteMetadataStore.boxName,
        bytes: Uint8List(0),
      );
    }
  });

  setUp(() async {
    await Hive.box<DrawingNote>('drawing_notes_box').clear();
    await Hive.box<TextNote>('text_note_box').clear();
  });

  tearDownAll(() async {
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, null);
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> confirmDeleteAndSettle(WidgetTester tester) async {
    await tester.tap(find.text('Delete'));
    await tester.pump();
    for (int i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> seedSampleCollections() async {
    final drawingBox = Hive.box<DrawingNote>('drawing_notes_box');
    await drawingBox.addAll([
      DrawingNote(
        collection: 'Physics',
        title: 'Forces',
        fileName: 'd_forces.json',
        date: DateTime(2026, 1, 1),
      ),
      DrawingNote(
        collection: 'Physics',
        title: 'Optics',
        fileName: 'd_optics.json',
        date: DateTime(2026, 1, 2),
      ),
      DrawingNote(
        collection: 'Math',
        title: 'Calculus',
        fileName: 'd_calc.json',
        date: DateTime(2026, 1, 3),
      ),
      DrawingNote(
        collection: 'Chemistry',
        title: 'Bonds',
        fileName: 'd_bonds.json',
        date: DateTime(2026, 1, 4),
      ),
    ]);

    final textBox = Hive.box<TextNote>('text_note_box');
    await textBox.addAll([
      TextNote(
        collection: 'Biology',
        title: 'Cells',
        fileName: 't_cells.json',
        date: DateTime(2026, 1, 1),
      ),
      TextNote(
        collection: 'Biology',
        title: 'Genetics',
        fileName: 't_genetics.json',
        date: DateTime(2026, 1, 2),
      ),
      TextNote(
        collection: 'History',
        title: 'Renaissance',
        fileName: 't_ren.json',
        date: DateTime(2026, 1, 3),
      ),
    ]);
  }

  testWidgets(
      'Handwriting collections support long-press selection, rename only on 1, select all, cancel, and bulk delete',
      (WidgetTester tester) async {
    await seedSampleCollections();

    await tester.pumpWidget(
      MaterialApp(theme: KittyTheme.light(), home: const Homescreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Physics'), findsOneWidget);
    expect(find.text('Math'), findsOneWidget);
    expect(find.text('Chemistry'), findsOneWidget);

    // Long-press Physics -> enters selection mode.
    await tester.longPress(find.text('Physics'));
    await tester.pumpAndSettle();

    expect(find.text('1 selected'), findsOneWidget);
    expect(find.byType(Checkbox), findsNWidgets(3));
    expect(find.byTooltip('Rename collection'), findsOneWidget);
    expect(find.byTooltip('Delete selected'), findsOneWidget);
    expect(find.byTooltip('Select All'), findsOneWidget);
    expect(find.byTooltip('Cancel'), findsOneWidget);

    // Tap Math -> 2 selected -> Rename option hidden!
    await tester.tap(find.text('Math'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
    expect(find.byTooltip('Rename collection'), findsNothing);
    expect(find.byTooltip('Delete selected'), findsOneWidget);

    // Cancel exits selection mode without modifying anything.
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsNothing);
    expect(find.byType(Checkbox), findsNothing);
    expect(Hive.box<DrawingNote>('drawing_notes_box').length, 4);

    // Re-enter selection mode on Physics and rename it to Mechanics.
    await tester.longPress(find.text('Physics'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Rename collection'));
    await tester.pumpAndSettle();

    expect(find.text('Rename Collection'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Mechanics');
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();

    // Auto-exits selection mode and renames both Physics notes, leaving others untouched.
    expect(find.text('1 selected'), findsNothing);
    expect(find.text('Mechanics'), findsOneWidget);
    expect(find.text('Physics'), findsNothing);
    final drawingBox = Hive.box<DrawingNote>('drawing_notes_box');
    expect(
      drawingBox.values.where((n) => n.collection == 'Mechanics').length,
      2,
    );

    // Select Chemistry and Math, then delete -> shows confirmation with counts.
    await tester.longPress(find.text('Chemistry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Math'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete selected'));
    await tester.pumpAndSettle();

    expect(find.text('Delete 2 collections?'), findsOneWidget);
    expect(
      find.textContaining('2 contained notes'),
      findsOneWidget,
    );
    await confirmDeleteAndSettle(tester);

    // Auto-exits selection mode; only Mechanics drawings remain; TextNotes untouched!
    expect(find.text('2 selected'), findsNothing);
    expect(drawingBox.length, 2);
    expect(
      drawingBox.values.every((n) => n.collection == 'Mechanics'),
      isTrue,
    );
    expect(Hive.box<TextNote>('text_note_box').length, 3);
  });

  testWidgets(
      'Text note collections support multi-selection, Select All, rename, and deletion without touching drawings',
      (WidgetTester tester) async {
    await seedSampleCollections();

    await tester.pumpWidget(
      MaterialApp(theme: KittyTheme.light(), home: const Homescreen()),
    );
    await tester.pumpAndSettle();

    // Switch to Text Notes tab
    await tester.tap(find.text('Text Notes'));
    await tester.pumpAndSettle();

    expect(find.text('Biology'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);

    // Long-press Biology -> Select All -> 2 selected, Rename hidden.
    await tester.longPress(find.text('Biology'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.byTooltip('Rename collection'), findsOneWidget);

    await tester.tap(find.byTooltip('Select All'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
    expect(find.byTooltip('Rename collection'), findsNothing);

    // Deselect History -> back to 1 selected -> Rename appears.
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.byTooltip('Rename collection'), findsOneWidget);

    // Switching tab exits selection mode safely.
    await tester.tap(find.text('Handwriting'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsNothing);
    expect(find.byType(Checkbox), findsNothing);

    // Switch back to Text Notes, select History and delete.
    await tester.tap(find.text('Text Notes'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('History'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete selected'));
    await tester.pumpAndSettle();

    expect(find.text('Delete 1 collection?'), findsOneWidget);
    expect(find.textContaining('1 contained note'), findsOneWidget);
    await confirmDeleteAndSettle(tester);

    expect(Hive.box<TextNote>('text_note_box').length, 2);
    expect(find.text('History'), findsNothing);
    expect(find.text('Biology'), findsOneWidget);
    expect(Hive.box<DrawingNote>('drawing_notes_box').length, 4);
  });

  testWidgets(
      'CollectionDrawings supports multi-selection of notes without Rename and deletes confirmed items only',
      (WidgetTester tester) async {
    await seedSampleCollections();

    await tester.pumpWidget(
      MaterialApp(
        theme: KittyTheme.light(),
        home: const CollectionDrawings(collectionName: 'Physics'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Forces'), findsOneWidget);
    expect(find.text('Optics'), findsOneWidget);

    await tester.longPress(find.text('Forces'));
    await tester.pumpAndSettle();

    expect(find.text('1 selected'), findsOneWidget);
    expect(find.byType(Checkbox), findsNWidgets(2));
    // Must NOT provide a Rename option for notes in selection mode.
    expect(find.byTooltip('Rename collection'), findsNothing);
    expect(find.byIcon(Icons.drive_file_rename_outline), findsNothing);

    // Tap Optics to select it -> 2 selected, then tap Optics again -> 1 selected.
    await tester.tap(find.text('Optics'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);

    await tester.tap(find.text('Optics'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);

    // Delete Forces only.
    await tester.tap(find.byTooltip('Delete selected'));
    await tester.pumpAndSettle();
    expect(find.text('Delete 1 drawing?'), findsOneWidget);
    await confirmDeleteAndSettle(tester);

    expect(find.text('1 selected'), findsNothing);
    expect(find.text('Forces'), findsNothing);
    expect(find.text('Optics'), findsOneWidget);
    // Math & Chemistry drawings remain untouched!
    expect(Hive.box<DrawingNote>('drawing_notes_box').length, 3);
  });

  testWidgets(
      'CollectionNotes supports multi-selection of text notes, Select All, Cancel, and confirmed deletion without Rename',
      (WidgetTester tester) async {
    await seedSampleCollections();

    await tester.pumpWidget(
      MaterialApp(
        theme: KittyTheme.light(),
        home: const CollectionNotes(collectionName: 'Biology'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cells'), findsOneWidget);
    expect(find.text('Genetics'), findsOneWidget);

    await tester.longPress(find.text('Cells'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.byIcon(Icons.drive_file_rename_outline), findsNothing);

    await tester.tap(find.byTooltip('Select All'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);

    // Cancel exits selection mode without deleting.
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsNothing);
    expect(Hive.box<TextNote>('text_note_box').length, 3);

    // Re-select both Biology notes and confirm delete.
    await tester.longPress(find.text('Cells'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Select All'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete selected'));
    await tester.pumpAndSettle();

    expect(find.text('Delete 2 notes?'), findsOneWidget);
    await confirmDeleteAndSettle(tester);

    expect(find.text('2 selected'), findsNothing);
    expect(find.text('No notes in this notebook yet.'), findsOneWidget);
    // History text note remains untouched!
    expect(Hive.box<TextNote>('text_note_box').length, 1);
  });
}
