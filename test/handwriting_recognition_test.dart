import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_digital_ink_recognition/google_mlkit_digital_ink_recognition.dart'
    as mdir;
import 'package:hive/hive.dart';
import 'package:notepnp/Drawingscreen.dart';
import 'package:notepnp/models/note.dart';
import 'package:notepnp/models/strokes.dart';
import 'package:notepnp/models/textnote.dart';
import 'package:notepnp/services/handwriting_recognition_service.dart';
import 'package:notepnp/services/note_metadata_store.dart';

class _FakeDigitalInkAdapter implements DigitalInkClientAdapter {
  bool modelDownloaded;
  bool downloadShouldSucceed;
  bool throwTimeoutOnDownload;
  bool throwTimeoutOnRecognize;
  PlatformException? platformErrorOnDownload;
  PlatformException? platformErrorOnRecognize;
  List<String> Function(mdir.Ink ink, mdir.DigitalInkRecognitionContext? ctx)?
      onRecognize;

  int downloadCalls = 0;
  int recognizeCalls = 0;
  bool closed = false;
  final List<mdir.Ink> capturedInks = [];
  final List<mdir.DigitalInkRecognitionContext?> capturedContexts = [];

  _FakeDigitalInkAdapter({
    this.modelDownloaded = true,
    this.downloadShouldSucceed = true,
    this.throwTimeoutOnDownload = false,
    this.throwTimeoutOnRecognize = false,
    this.platformErrorOnDownload,
    this.platformErrorOnRecognize,
    this.onRecognize,
  });

  @override
  Future<bool> isModelDownloaded(String languageCode) async {
    return modelDownloaded;
  }

  @override
  Future<bool> downloadModel(
    String languageCode, {
    bool isWifiRequired = false,
  }) async {
    downloadCalls++;
    if (throwTimeoutOnDownload) {
      throw TimeoutException('Download timed out');
    }
    if (platformErrorOnDownload != null) {
      throw platformErrorOnDownload!;
    }
    if (downloadShouldSucceed) {
      modelDownloaded = true;
      return true;
    }
    return false;
  }

  @override
  Future<List<mdir.RecognitionCandidate>> recognize(
    String languageCode,
    mdir.Ink ink, {
    mdir.DigitalInkRecognitionContext? context,
  }) async {
    recognizeCalls++;
    capturedInks.add(ink);
    capturedContexts.add(context);
    if (throwTimeoutOnRecognize) {
      throw TimeoutException('Recognition timed out');
    }
    if (platformErrorOnRecognize != null) {
      throw platformErrorOnRecognize!;
    }
    final texts = onRecognize?.call(ink, context) ?? const ['Hello'];
    return [
      for (int i = 0; i < texts.length; i++)
        mdir.RecognitionCandidate(text: texts[i], score: i * 0.1),
    ];
  }

  @override
  Future<void> close() async {
    closed = true;
  }
}

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('notepnp_ink_test_');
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

  tearDownAll(() async {
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('HandwritingRecognitionService unit tests', () {
    test('recognizes simple word "Hello" with preserved points & timestamps', () async {
      final adapter = _FakeDigitalInkAdapter(
        modelDownloaded: true,
        onRecognize: (_, _) => ['Hello', 'Hallo'],
      );
      final service = HandwritingRecognitionService(adapter: adapter);

      final strokes = [
        Stroke(
          points: const [Offset(10, 50), Offset(10, 90), Offset(25, 70)],
          timestamps: const [1000, 1020, 1045],
          color: Colors.black,
          strokeWidth: 4.5,
        ),
        Stroke(
          points: const [Offset(40, 65), Offset(50, 75)],
          timestamps: const [1100, 1130],
          color: Colors.black,
          strokeWidth: 4.5,
        ),
      ];

      final result = await service.recognizeStrokes(
        strokes,
        writingWidth: 400,
        writingHeight: 800,
      );

      expect(result.text, 'Hello');
      expect(result.candidates, ['Hello', 'Hallo']);
      expect(adapter.downloadCalls, 0);
      expect(adapter.recognizeCalls, 1);
      expect(adapter.capturedInks.single.strokes.length, 2);
      expect(
        adapter.capturedInks.single.strokes[0].points.map((p) => p.t).toList(),
        [1000, 1020, 1045],
      );
      expect(
        adapter.capturedInks.single.strokes[1].points.map((p) => p.t).toList(),
        [1100, 1130],
      );
      expect(adapter.capturedContexts.single?.writingArea?.width, 400);
      expect(adapter.capturedContexts.single?.writingArea?.height, 800);

      await service.dispose();
      expect(adapter.closed, isTrue);
    });

    test('recognizes multi-word sentence across separate strokes & multi-line preContext', () async {
      final adapter = _FakeDigitalInkAdapter(
        modelDownloaded: true,
        onRecognize: (ink, ctx) {
          if (ink.strokes.first.points.first.y < 150) {
            return ['This is my'];
          }
          return ['notebook'];
        },
      );
      final service = HandwritingRecognitionService(adapter: adapter);

      final strokes = [
        // Line 1: 3 separate strokes
        Stroke(
          points: const [Offset(20, 60), Offset(40, 80)],
          timestamps: const [100, 120],
          color: Colors.black,
          strokeWidth: 4,
        ),
        Stroke(
          points: const [Offset(70, 65), Offset(90, 85)],
          timestamps: const [160, 180],
          color: Colors.black,
          strokeWidth: 4,
        ),
        Stroke(
          points: const [Offset(120, 60), Offset(150, 85)],
          timestamps: const [220, 240],
          color: Colors.black,
          strokeWidth: 4,
        ),
        // Line 2 (> 36px below line 1)
        Stroke(
          points: const [Offset(25, 220), Offset(100, 240)],
          timestamps: const [300, 340],
          color: Colors.black,
          strokeWidth: 4,
        ),
      ];

      final result = await service.recognizeStrokes(
        strokes,
        writingWidth: 400,
        writingHeight: 800,
      );

      expect(result.text, 'This is my\nnotebook');
      expect(adapter.recognizeCalls, 2);
      expect(adapter.capturedInks[0].strokes.length, 3);
      expect(adapter.capturedInks[1].strokes.length, 1);
      expect(adapter.capturedContexts[1]?.preContext, 'This is my');
    });

    test('handles empty canvas and highlighter-only strokes', () async {
      final adapter = _FakeDigitalInkAdapter(modelDownloaded: true);
      final service = HandwritingRecognitionService(adapter: adapter);

      await expectLater(
        () => service.recognizeStrokes(const []),
        throwsA(
          isA<HandwritingRecognitionException>().having(
            (e) => e.status,
            'status',
            HandwritingRecognitionStatus.noHandwriting,
          ),
        ),
      );

      await expectLater(
        () => service.recognizeStrokes([
          Stroke(
            points: const [Offset(10, 10), Offset(50, 10)],
            color: Colors.yellow,
            strokeWidth: 8,
            isHighlighter: true,
          ),
        ]),
        throwsA(
          isA<HandwritingRecognitionException>().having(
            (e) => e.status,
            'status',
            HandwritingRecognitionStatus.noHandwriting,
          ),
        ),
      );
      expect(adapter.recognizeCalls, 0);
    });

    test('handles download failure, timeout, offline network error, and recognition timeout/error', () async {
      final failedAdapter = _FakeDigitalInkAdapter(
        modelDownloaded: false,
        downloadShouldSucceed: false,
      );
      final failedService = HandwritingRecognitionService(adapter: failedAdapter);
      await expectLater(
        () => failedService.downloadModel(),
        throwsA(
          isA<HandwritingRecognitionException>().having(
            (e) => e.status,
            'status',
            HandwritingRecognitionStatus.modelDownloadFailed,
          ),
        ),
      );

      final dlTimeoutAdapter = _FakeDigitalInkAdapter(
        modelDownloaded: false,
        throwTimeoutOnDownload: true,
      );
      final dlTimeoutService =
          HandwritingRecognitionService(adapter: dlTimeoutAdapter);
      await expectLater(
        () => dlTimeoutService.downloadModel(),
        throwsA(
          isA<HandwritingRecognitionException>()
              .having(
                (e) => e.status,
                'status',
                HandwritingRecognitionStatus.modelDownloadFailed,
              )
              .having((e) => e.message, 'message', contains('timed out')),
        ),
      );

      final offlineAdapter = _FakeDigitalInkAdapter(
        modelDownloaded: false,
        platformErrorOnDownload: PlatformException(
          code: 'error',
          message: 'Waiting for network connection',
        ),
      );
      final offlineService = HandwritingRecognitionService(adapter: offlineAdapter);
      await expectLater(
        () => offlineService.downloadModel(),
        throwsA(
          isA<HandwritingRecognitionException>().having(
            (e) => e.status,
            'status',
            HandwritingRecognitionStatus.modelDownloadFailed,
          ),
        ),
      );

      final apiErrAdapter = _FakeDigitalInkAdapter(
        modelDownloaded: true,
        platformErrorOnRecognize: PlatformException(
          code: 'recognition Error',
          message: 'Play Services unavailable',
        ),
      );
      final apiErrService = HandwritingRecognitionService(adapter: apiErrAdapter);
      await expectLater(
        () => apiErrService.recognizeStrokes([
          Stroke(
            points: const [Offset(10, 10), Offset(40, 40)],
            timestamps: const [10, 30],
            color: Colors.black,
            strokeWidth: 4,
          ),
        ]),
        throwsA(
          isA<HandwritingRecognitionException>()
              .having(
                (e) => e.status,
                'status',
                HandwritingRecognitionStatus.recognitionFailed,
              )
              .having((e) => e.message, 'message', contains('Play Services')),
        ),
      );

      final timeoutAdapter = _FakeDigitalInkAdapter(
        modelDownloaded: true,
        throwTimeoutOnRecognize: true,
      );
      final timeoutService = HandwritingRecognitionService(adapter: timeoutAdapter);
      await expectLater(
        () => timeoutService.recognizeStrokes([
          Stroke(
            points: const [Offset(10, 10), Offset(40, 40)],
            timestamps: const [10, 30],
            color: Colors.black,
            strokeWidth: 4,
          ),
        ]),
        throwsA(
          isA<HandwritingRecognitionException>()
              .having(
                (e) => e.status,
                'status',
                HandwritingRecognitionStatus.recognitionFailed,
              )
              .having((e) => e.message, 'message', contains('timed out')),
        ),
      );
    });
  });

  group('Drawingscreen handwriting recognition widget tests', () {
    Future<void> drawStrokeOnCanvas(
      WidgetTester tester,
      Offset start,
      Offset end,
    ) async {
      final gesture = await tester.createGesture();
      await gesture.down(
        start,
        timeStamp: const Duration(milliseconds: 1000),
      );
      await tester.pump(const Duration(milliseconds: 20));
      await gesture.moveTo(
        Offset.lerp(start, end, 0.5)!,
        timeStamp: const Duration(milliseconds: 1020),
      );
      await tester.pump(const Duration(milliseconds: 20));
      await gesture.moveTo(
        end,
        timeStamp: const Duration(milliseconds: 1040),
      );
      await tester.pump(const Duration(milliseconds: 20));
      await gesture.up(timeStamp: const Duration(milliseconds: 1050));
      await tester.pumpAndSettle();
    }

    testWidgets('empty canvas shows No handwriting detected without downloading', (
      WidgetTester tester,
    ) async {
      final adapter = _FakeDigitalInkAdapter(modelDownloaded: false);
      final service = HandwritingRecognitionService(adapter: adapter);

      await tester.pumpWidget(
        MaterialApp(home: Drawingscreen(recognitionService: service)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Handwriting to text'));
      await tester.pumpAndSettle();

      expect(find.textContaining('No handwriting detected'), findsOneWidget);
      expect(adapter.downloadCalls, 0);
      expect(adapter.recognizeCalls, 0);
    });

    testWidgets(
        'downloads missing English model when requested, recognizes sentence offline, preserves strokes, and allows editing',
        (WidgetTester tester) async {
      final adapter = _FakeDigitalInkAdapter(
        modelDownloaded: false,
        onRecognize: (_, _) => ['This is my notebook', 'This is a notebook'],
      );
      final service = HandwritingRecognitionService(adapter: adapter);

      await tester.pumpWidget(
        MaterialApp(home: Drawingscreen(recognitionService: service)),
      );
      await tester.pumpAndSettle();

      // Draw multiple strokes using actual pointer events with timestamps.
      await drawStrokeOnCanvas(
        tester,
        const Offset(80, 160),
        const Offset(180, 160),
      );
      await drawStrokeOnCanvas(
        tester,
        const Offset(210, 160),
        const Offset(300, 160),
      );

      // Tap recognition button when model is not yet downloaded.
      await tester.tap(find.byTooltip('Handwriting to text'));
      await tester.pumpAndSettle();

      expect(find.text('Download Language Model'), findsOneWidget);
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();

      expect(adapter.downloadCalls, 1);
      expect(adapter.recognizeCalls, 1);
      expect(adapter.capturedInks.single.strokes.length, 2);
      // Verify real non-zero timestamps were captured from pointer events.
      final firstStrokeTs =
          adapter.capturedInks.single.strokes.first.points.map((p) => p.t).toList();
      expect(firstStrokeTs.length, greaterThanOrEqualTo(2));
      expect(firstStrokeTs.last, greaterThan(firstStrokeTs.first));

      // Recognized text sheet displays editable field & alternatives.
      expect(find.text('This is my notebook'), findsWidgets);
      expect(find.text('Edit recognized text'), findsOneWidget);
      expect(find.text('This is a notebook'), findsOneWidget);

      // Edit text and verify sheet updates without clearing canvas strokes.
      await tester.enterText(
        find.byType(TextField),
        'This is my edited notebook',
      );
      await tester.pumpAndSettle();
      expect(find.text('This is my edited notebook'), findsOneWidget);

      // Dismiss bottom sheet; Clear canvas button should still be enabled
      // (meaning original strokes remain intact on the canvas!).
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      final clearBtn = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.delete_outline),
      );
      expect(clearBtn.onPressed, isNotNull);

      // Recognize a second time: model is already downloaded, so no re-download!
      await tester.tap(find.byTooltip('Handwriting to text'));
      await tester.pumpAndSettle();
      expect(adapter.downloadCalls, 1);
      expect(adapter.recognizeCalls, 2);
    });

    testWidgets('shows failure dialog with Retry when recognition times out', (
      WidgetTester tester,
    ) async {
      final adapter = _FakeDigitalInkAdapter(
        modelDownloaded: true,
        throwTimeoutOnRecognize: true,
      );
      final service = HandwritingRecognitionService(adapter: adapter);

      await tester.pumpWidget(
        MaterialApp(home: Drawingscreen(recognitionService: service)),
      );
      await tester.pumpAndSettle();

      await drawStrokeOnCanvas(
        tester,
        const Offset(100, 160),
        const Offset(200, 160),
      );

      await tester.tap(find.byTooltip('Handwriting to text'));
      await tester.pumpAndSettle();

      expect(find.text('Recognition Failed'), findsOneWidget);
      expect(find.textContaining('timed out'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      // Fix timeout and tap Retry -> succeeds!
      adapter.throwTimeoutOnRecognize = false;
      adapter.onRecognize = (_, _) => ['Hello'];
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Hello'), findsWidgets);
    });
  });
}
