import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:notepnp/Drawingscreen.dart';
import 'package:notepnp/Home.dart';
import 'package:notepnp/models/note.dart';
import 'package:notepnp/models/textnote.dart';
import 'package:notepnp/services/media_service.dart';
import 'package:notepnp/services/note_metadata_store.dart';
import 'package:notepnp/texteditor.dart';
import 'package:notepnp/theme/kitty_theme.dart';

Future<Uint8List> _createSamplePngBytes() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 24, 24),
    Paint()..color = const Color(0xFFE99545),
  );
  final picture = recorder.endRecording();
  final img = await picture.toImage(24, 24);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  late Directory tempDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = await Directory.systemTemp.createTemp('notepnp_img_export_test_');
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (call) async {
      return tempDir.path;
    });

    Hive.init(tempDir.path);
    if (!Hive.isAdapterRegistered(2)) {
      Hive.registerAdapter(DrawingNoteAdapter());
    }
    if (!Hive.isAdapterRegistered(3)) {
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
    await Hive.box<dynamic>(NoteMetadataStore.boxName).clear();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MediaService.channel, null);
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

  testWidgets(
      'Pinned filter chip and collection pinned tag are removed across all 3 tabs',
      (WidgetTester tester) async {
    final drawingBox = Hive.box<DrawingNote>('drawing_notes_box');
    await drawingBox.add(
      DrawingNote(
        collection: 'Physics',
        title: 'Vectors',
        fileName: 'vectors.json',
        date: DateTime(2026, 2, 1),
      ),
    );
    await NoteMetadataStore.togglePin('vectors.json');

    final textBox = Hive.box<TextNote>('text_note_box');
    await textBox.add(
      TextNote(
        collection: 'Biology',
        title: 'Mitosis',
        fileName: 'mitosis.json',
        date: DateTime(2026, 2, 2),
      ),
    );
    await NoteMetadataStore.togglePin('mitosis.json');

    await tester.pumpWidget(
      MaterialApp(theme: KittyTheme.light(), home: const Homescreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pinned'), findsNothing);
    expect(find.text('Physics'), findsOneWidget);
    expect(find.text('1 note'), findsOneWidget);
    expect(find.textContaining('pinned'), findsNothing);

    await tester.tap(find.text('Text Notes'));
    await tester.pumpAndSettle();

    expect(find.text('Pinned'), findsNothing);
    expect(find.text('Biology'), findsOneWidget);
    expect(find.text('1 note'), findsOneWidget);
    expect(find.textContaining('pinned'), findsNothing);

    await tester.tap(find.text('Study Tasks'));
    await tester.pumpAndSettle();

    expect(find.text('Pinned'), findsNothing);
  });

  Future<void> pumpAsyncChain(WidgetTester tester, {int steps = 10}) async {
    await tester.pump();
    for (int i = 0; i < steps; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  testWidgets(
      'Drawingscreen shows Export menu with PNG/JPEG, DCIM/Notepnp path, and PNG-only remove background option',
      (WidgetTester tester) async {
    final exportedCalls = <Map<String, dynamic>>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MediaService.channel, (call) async {
      if (call.method == 'exportImage') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        exportedCalls.add(args);
        return 'DCIM/Notepnp/${args['fileName']}';
      }
      return null;
    });

    await tester.pumpWidget(
      MaterialApp(theme: KittyTheme.light(), home: const Drawingscreen()),
    );
    await tester.pumpAndSettle();

    // Open overflow menu and verify "Export" replaces "Export as PNG".
    final appBarMenu = find.descendant(
      of: find.byType(AppBar),
      matching: find.byType(PopupMenuButton<String>),
    );
    await tester.tap(appBarMenu);
    await tester.pumpAndSettle();
    expect(find.text('Export'), findsOneWidget);
    expect(find.text('Export as PNG'), findsNothing);

    await tester.tap(find.text('Export'));
    await tester.pumpAndSettle();

    expect(find.text('Export Drawing'), findsOneWidget);
    expect(find.text('PNG'), findsOneWidget);
    expect(find.text('JPEG'), findsOneWidget);
    expect(find.text('Remove background'), findsOneWidget);
    expect(find.textContaining('DCIM/Notepnp'), findsOneWidget);

    // Selecting JPEG hides "Remove background".
    await tester.tap(find.text('JPEG'));
    await tester.pumpAndSettle();
    expect(find.text('Remove background'), findsNothing);
    expect(find.text('Export JPEG'), findsOneWidget);

    // Switching back to PNG shows "Remove background" again.
    await tester.tap(find.text('PNG'));
    await tester.pumpAndSettle();
    expect(find.text('Remove background'), findsOneWidget);

    // Enable "Remove background" and export PNG.
    await tester.tap(find.text('Remove background'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export PNG'));
    await pumpAsyncChain(tester);

    expect(exportedCalls.length, 1);
    expect(exportedCalls.first['format'], 'png');
    expect((exportedCalls.first['fileName'] as String).endsWith('.png'), isTrue);

    // Verify rendered PNG has transparent top-left pixel when background removed.
    final exportedBytes = exportedCalls.first['pngBytes'] as Uint8List;
    final decoded = await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(exportedBytes);
      final frame = await codec.getNextFrame();
      final rgba = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      codec.dispose();
      frame.image.dispose();
      return rgba!;
    });
    // Alpha channel of pixel (0, 0) is byte index 3 -> 0 (transparent).
    expect(decoded!.getUint8(3), 0);

    expect(find.text('Exported as PNG'), findsOneWidget);
    expect(find.textContaining('DCIM/Notepnp/'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    // Now test JPEG export.
    await tester.tap(appBarMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('JPEG'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export JPEG'));
    await pumpAsyncChain(tester);

    expect(exportedCalls.length, 2);
    expect(exportedCalls[1]['format'], 'jpeg');
    expect((exportedCalls[1]['fileName'] as String).endsWith('.jpg'), isTrue);
    expect(find.text('Exported as JPEG'), findsOneWidget);
  });

  testWidgets(
      'Drawingscreen imports image with move/resize sensitivity, long-press selection, no check icon, and Move to back / Move to front',
      (WidgetTester tester) async {
    final sampleFile = File('${tempDir.path}/sample_canvas.png');
    final bytes = await tester.runAsync(_createSamplePngBytes);
    await tester.runAsync(() => sampleFile.writeAsBytes(bytes!));

    final exportedCalls = <Map<String, dynamic>>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MediaService.channel, (call) async {
      if (call.method == 'pickImage') {
        return sampleFile.path;
      }
      if (call.method == 'exportImage') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        exportedCalls.add(args);
        return 'DCIM/Notepnp/${args['fileName']}';
      }
      return null;
    });

    await tester.pumpWidget(
      MaterialApp(theme: KittyTheme.light(), home: const Drawingscreen()),
    );
    await tester.pumpAndSettle();

    // Draw a blue stroke across the middle of the canvas first.
    await tester.tap(find.byIcon(Icons.circle).last);
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(50, 220), const Offset(350, 0));
    await tester.pumpAndSettle();

    final importBtn = find.byTooltip('Import image');
    expect(importBtn, findsOneWidget);
    await tester.ensureVisible(importBtn);
    await tester.pumpAndSettle();
    await tester.tap(importBtn);
    await pumpAsyncChain(tester);

    // Selected image overlay has NO check icon, has 3-dot Image options & Delete.
    expect(find.byIcon(Icons.check), findsNothing);
    expect(find.byTooltip('Image options'), findsOneWidget);
    expect(find.byTooltip('Delete image'), findsOneWidget);

    // Open 3-dot Image options menu -> Move to front / Move to back exist.
    await tester.tap(find.byTooltip('Image options'));
    await tester.pumpAndSettle();
    expect(find.text('Move to back'), findsOneWidget);
    expect(find.text('Move to front'), findsOneWidget);

    // Move to front -> deselects and covers the blue stroke underneath.
    await tester.tap(find.text('Move to front'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Image options'), findsNothing);

    // Long-press on the image (around center where it was placed) -> selects it again!
    await tester.longPressAt(const Offset(350, 220));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Image options'), findsOneWidget);
    expect(find.byTooltip('Delete image'), findsOneWidget);

    // Move to back -> deselects and lets strokes render on top of the image.
    await tester.tap(find.byTooltip('Image options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to back'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Image options'), findsNothing);

    // Long-press again and delete the image via its overlay Delete button.
    await tester.longPressAt(const Offset(350, 220));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete image'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Image options'), findsNothing);

    // Canvas scrollbar is present and dragging it scrolls the canvas vertically.
    final scrollbarFinder = find.bySemanticsLabel('Canvas scrollbar');
    expect(scrollbarFinder, findsOneWidget);
    final ivBefore = tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!
        .value
        .getTranslation()
        .y;
    await tester.drag(scrollbarFinder, const Offset(0, 120));
    await tester.pumpAndSettle();
    final ivAfter = tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!
        .value
        .getTranslation()
        .y;
    expect(ivAfter, lessThan(ivBefore));
  });

  testWidgets('TextEditorContainer imports and renders image embed',
      (WidgetTester tester) async {
    final sampleFile = File('${tempDir.path}/sample_editor.png');
    final bytes = await tester.runAsync(_createSamplePngBytes);
    await tester.runAsync(() => sampleFile.writeAsBytes(bytes!));

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MediaService.channel, (call) async {
      if (call.method == 'pickImage') {
        return sampleFile.path;
      }
      return null;
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: KittyTheme.light(),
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

    // Text editor includes an interactive Scrollbar attached to QuillEditor.
    expect(find.byType(Scrollbar), findsOneWidget);

    // Import image tool is NOT in AppBar; it lives inside the Tools toolbar group.
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byTooltip('Import image'),
      ),
      findsNothing,
    );
    expect(find.byTooltip('Import image'), findsNothing);

    await tester.tap(find.text('Tools'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Import image'), findsOneWidget);

    await tester.tap(find.byTooltip('Import image'));
    await pumpAsyncChain(tester);

    // Embedded image is rendered inside the editor with a remove button.
    expect(find.byType(Image), findsOneWidget);
    expect(find.byTooltip('Remove image'), findsOneWidget);

    // Removing the embedded image removes it from the document.
    await tester.tap(find.byTooltip('Remove image'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);

    // Focus remains consistent while typing characters across rebuilds.
    final editorFinder = find.byType(QuillEditor);
    await tester.tap(editorFinder);
    await tester.pumpAndSettle();
    final quillEditor = tester.widget<QuillEditor>(editorFinder);
    expect(quillEditor.focusNode.hasFocus, isTrue);

    quillEditor.controller.replaceText(
      0,
      0,
      'A',
      const TextSelection.collapsed(offset: 1),
    );
    await tester.pumpAndSettle();
    expect(quillEditor.focusNode.hasFocus, isTrue);
    expect(quillEditor.controller.selection, const TextSelection.collapsed(offset: 1));
    expect(find.text('1 words • 1 chars'), findsOneWidget);

    quillEditor.controller.replaceText(
      1,
      0,
      'B',
      const TextSelection.collapsed(offset: 2),
    );
    await tester.pumpAndSettle();
    expect(quillEditor.focusNode.hasFocus, isTrue);
    expect(quillEditor.controller.selection, const TextSelection.collapsed(offset: 2));
    expect(find.text('1 words • 2 chars'), findsOneWidget);

    // Font family button uses real Android system fonts instead of unbundled fonts.
    await tester.tap(find.text('Text'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(QuillToolbarFontFamilyButton));
    await tester.pumpAndSettle();

    expect(find.text('Serif'), findsOneWidget);
    expect(find.text('Monospace'), findsOneWidget);
    expect(find.text('Cursive'), findsOneWidget);
    expect(find.text('Ibarra Real Nova'), findsNothing);
    expect(find.text('SquarePeg'), findsNothing);
    expect(find.text('Pacifico'), findsNothing);

    // Select all text and apply Serif font family.
    quillEditor.controller.updateSelection(
      const TextSelection(baseOffset: 0, extentOffset: 2),
      ChangeSource.local,
    );
    await tester.tap(find.text('Serif'));
    await tester.pumpAndSettle();
    expect(
      quillEditor.controller.getSelectionStyle().attributes[Attribute.font.key]?.value,
      'serif',
    );
  });
}
