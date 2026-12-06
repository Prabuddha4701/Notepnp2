import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:google_mlkit_digital_ink_recognition/google_mlkit_digital_ink_recognition.dart'
    as mdir;
import 'package:notepnp/models/strokes.dart';

enum HandwritingRecognitionStatus {
  checkingModel,
  modelMissing,
  downloadingModel,
  modelReady,
  recognizing,
  completed,
  noHandwriting,
  modelDownloadFailed,
  recognitionFailed,
}

class HandwritingRecognitionException implements Exception {
  final HandwritingRecognitionStatus status;
  final String message;

  const HandwritingRecognitionException(this.status, this.message);

  @override
  String toString() => message;
}

class RecognitionResultData {
  final String text;
  final List<String> candidates;

  const RecognitionResultData({
    required this.text,
    this.candidates = const [],
  });
}

/// Abstraction over ML Kit Digital Ink APIs so production uses Google ML Kit
/// and tests can verify workflows, timeouts, and error handling deterministically.
abstract class DigitalInkClientAdapter {
  Future<bool> isModelDownloaded(String languageCode);
  Future<bool> downloadModel(String languageCode, {bool isWifiRequired = false});
  Future<List<mdir.RecognitionCandidate>> recognize(
    String languageCode,
    mdir.Ink ink, {
    mdir.DigitalInkRecognitionContext? context,
  });
  Future<void> close();
}

class MlKitDigitalInkClientAdapter implements DigitalInkClientAdapter {
  final mdir.DigitalInkRecognizerModelManager _modelManager =
      mdir.DigitalInkRecognizerModelManager();
  mdir.DigitalInkRecognizer? _recognizer;
  String? _activeLanguage;

  mdir.DigitalInkRecognizer _getOrCreateRecognizer(String languageCode) {
    if (_recognizer != null && _activeLanguage == languageCode) {
      return _recognizer!;
    }
    _recognizer?.close();
    _recognizer = mdir.DigitalInkRecognizer(languageCode: languageCode);
    _activeLanguage = languageCode;
    return _recognizer!;
  }

  bool get _isSupportedPlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  Future<bool> isModelDownloaded(String languageCode) async {
    if (!_isSupportedPlatform) return false;
    return _modelManager.isModelDownloaded(languageCode);
  }

  @override
  Future<bool> downloadModel(
    String languageCode, {
    bool isWifiRequired = false,
  }) async {
    if (!_isSupportedPlatform) {
      throw MissingPluginException(
        'Digital Ink recognition is only supported on Android and iOS.',
      );
    }
    return _modelManager.downloadModel(
      languageCode,
      isWifiRequired: isWifiRequired,
    );
  }

  @override
  Future<List<mdir.RecognitionCandidate>> recognize(
    String languageCode,
    mdir.Ink ink, {
    mdir.DigitalInkRecognitionContext? context,
  }) async {
    if (!_isSupportedPlatform) {
      throw MissingPluginException(
        'Digital Ink recognition is only supported on Android and iOS.',
      );
    }
    final recognizer = _getOrCreateRecognizer(languageCode);
    return recognizer.recognize(ink, context: context);
  }

  @override
  Future<void> close() async {
    final rec = _recognizer;
    _recognizer = null;
    _activeLanguage = null;
    if (rec != null) {
      await rec.close();
    }
  }
}

class HandwritingRecognitionService {
  static const String defaultEnglishLanguageCode = 'en-US';
  static const Duration operationTimeout = Duration(seconds: 25);

  final DigitalInkClientAdapter _adapter;
  final Duration timeout;
  final Set<Timer> _activeTimers = <Timer>{};
  bool _isDisposed = false;
  bool _isBusy = false;

  HandwritingRecognitionService({
    DigitalInkClientAdapter? adapter,
    this.timeout = operationTimeout,
  }) : _adapter = adapter ?? MlKitDigitalInkClientAdapter();

  Future<T> _runWithTimeout<T>(Future<T> future) {
    final completer = Completer<T>();
    late final Timer timer;
    timer = Timer(timeout, () {
      _activeTimers.remove(timer);
      if (!completer.isCompleted) {
        completer.completeError(
          TimeoutException('Operation timed out after ${timeout.inSeconds}s'),
        );
      }
    });
    _activeTimers.add(timer);
    future.then(
      (value) {
        timer.cancel();
        _activeTimers.remove(timer);
        if (!completer.isCompleted) completer.complete(value);
      },
      onError: (Object error, StackTrace stackTrace) {
        timer.cancel();
        _activeTimers.remove(timer);
        if (!completer.isCompleted) completer.completeError(error, stackTrace);
      },
    );
    return completer.future;
  }

  bool get isBusy => _isBusy;

  static String statusLabel(HandwritingRecognitionStatus status) {
    switch (status) {
      case HandwritingRecognitionStatus.checkingModel:
        return 'Checking English language model...';
      case HandwritingRecognitionStatus.modelMissing:
        return 'English language model not downloaded';
      case HandwritingRecognitionStatus.downloadingModel:
        return 'Downloading English language model...';
      case HandwritingRecognitionStatus.modelReady:
        return 'Model ready · Ready to recognize';
      case HandwritingRecognitionStatus.recognizing:
        return 'Recognizing handwriting...';
      case HandwritingRecognitionStatus.completed:
        return 'Recognition completed';
      case HandwritingRecognitionStatus.noHandwriting:
        return 'No handwriting detected';
      case HandwritingRecognitionStatus.modelDownloadFailed:
        return 'Model download failed';
      case HandwritingRecognitionStatus.recognitionFailed:
        return 'Recognition failed';
    }
  }

  static List<Stroke> filterHandwritingStrokes(List<Stroke> allStrokes) {
    return allStrokes.where((s) {
      if (s.isHighlighter || s.points.isEmpty) return false;
      return s.points.any((p) => p.dx.isFinite && p.dy.isFinite);
    }).toList();
  }

  /// Groups strokes into visual lines using vertical bounding-box proximity
  /// while preserving stroke point order and actual pointer timestamps.
  static List<List<Stroke>> groupStrokesIntoLines(List<Stroke> strokes) {
    if (strokes.isEmpty) return const [];

    final items = <_StrokeBounds>[];
    for (int idx = 0; idx < strokes.length; idx++) {
      final stroke = strokes[idx];
      final validPoints = stroke.points
          .where((p) => p.dx.isFinite && p.dy.isFinite)
          .toList();
      if (validPoints.isEmpty) continue;

      double minY = validPoints.first.dy;
      double maxY = validPoints.first.dy;
      for (final p in validPoints) {
        if (p.dy < minY) minY = p.dy;
        if (p.dy > maxY) maxY = p.dy;
      }
      items.add(
        _StrokeBounds(
          stroke: stroke,
          orderIndex: idx,
          minY: minY,
          maxY: maxY,
        ),
      );
    }

    if (items.isEmpty) return const [];

    items.sort((a, b) => a.minY.compareTo(b.minY));

    final lines = <List<_StrokeBounds>>[];
    List<_StrokeBounds> currentLine = [items.first];
    double lineMinY = items.first.minY;
    double lineMaxY = items.first.maxY;

    for (int i = 1; i < items.length; i++) {
      final item = items[i];
      const lineGapThreshold = 36.0;
      final overlapsOrNear = item.minY <= lineMaxY + lineGapThreshold &&
          item.maxY >= lineMinY - lineGapThreshold;
      if (overlapsOrNear) {
        currentLine.add(item);
        lineMinY = math.min(lineMinY, item.minY);
        lineMaxY = math.max(lineMaxY, item.maxY);
      } else {
        lines.add(currentLine);
        currentLine = [item];
        lineMinY = item.minY;
        lineMaxY = item.maxY;
      }
    }
    lines.add(currentLine);

    return lines.map((line) {
      // Preserve original chronological drawing order within each line so
      // multi-stroke letters (e.g. 't', 'i') and timestamps remain consistent.
      line.sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
      return line.map((item) => item.stroke).toList();
    }).toList();
  }

  /// Converts a list of canvas strokes into an ML Kit [mdir.Ink] object using
  /// actual captured pointer timestamps where available.
  static mdir.Ink buildInkFromStrokes(List<Stroke> strokes) {
    final ink = mdir.Ink();
    int? lastTs;

    for (final stroke in strokes) {
      final mlStroke = mdir.Stroke();
      final hasExactTimestamps =
          stroke.timestamps.length == stroke.points.length &&
              stroke.timestamps.isNotEmpty;

      for (int i = 0; i < stroke.points.length; i++) {
        final p = stroke.points[i];
        if (!p.dx.isFinite || !p.dy.isFinite) continue;

        int t;
        if (hasExactTimestamps) {
          t = stroke.timestamps[i];
          if (lastTs != null && t <= lastTs) {
            t = lastTs + 1;
          }
        } else {
          t = (lastTs ?? 0) + 16;
        }
        lastTs = t;

        mlStroke.points.add(mdir.StrokePoint(x: p.dx, y: p.dy, t: t));
      }

      if (mlStroke.points.isNotEmpty) {
        ink.strokes.add(mlStroke);
      }
    }

    return ink;
  }

  Future<bool> isModelDownloaded({
    String languageCode = defaultEnglishLanguageCode,
  }) async {
    if (_isDisposed) return false;
    try {
      return await _runWithTimeout(
        _adapter.isModelDownloaded(languageCode),
      );
    } on TimeoutException {
      return false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> downloadModel({
    String languageCode = defaultEnglishLanguageCode,
  }) async {
    if (_isDisposed) {
      throw const HandwritingRecognitionException(
        HandwritingRecognitionStatus.modelDownloadFailed,
        'Screen was closed.',
      );
    }
    if (_isBusy) {
      throw const HandwritingRecognitionException(
        HandwritingRecognitionStatus.modelDownloadFailed,
        'Another recognition or download operation is already in progress.',
      );
    }

    _isBusy = true;
    try {
      final alreadyDownloaded = await _runWithTimeout(
        _adapter.isModelDownloaded(languageCode),
      );
      if (alreadyDownloaded) return;

      final success = await _runWithTimeout(
        _adapter.downloadModel(languageCode, isWifiRequired: false),
      );
      if (!success) {
        throw const HandwritingRecognitionException(
          HandwritingRecognitionStatus.modelDownloadFailed,
          'Could not download the English language model. Check your internet connection and try again.',
        );
      }
    } on HandwritingRecognitionException {
      rethrow;
    } on TimeoutException {
      throw const HandwritingRecognitionException(
        HandwritingRecognitionStatus.modelDownloadFailed,
        'Language model download timed out after 25 seconds. Please check your internet connection and retry.',
      );
    } on MissingPluginException {
      throw const HandwritingRecognitionException(
        HandwritingRecognitionStatus.modelDownloadFailed,
        'Digital Ink model download is only supported on Android/iOS devices.',
      );
    } on PlatformException catch (e) {
      throw HandwritingRecognitionException(
        HandwritingRecognitionStatus.modelDownloadFailed,
        _friendlyPlatformError(
          e,
          fallback: 'Failed to download the English language model.',
        ),
      );
    } catch (e) {
      throw HandwritingRecognitionException(
        HandwritingRecognitionStatus.modelDownloadFailed,
        'Model download failed: $e',
      );
    } finally {
      _isBusy = false;
    }
  }

  Future<RecognitionResultData> recognizeStrokes(
    List<Stroke> allStrokes, {
    String languageCode = defaultEnglishLanguageCode,
    double writingWidth = 0,
    double writingHeight = 0,
    bool Function()? isCancelled,
  }) async {
    if (_isDisposed) {
      throw const HandwritingRecognitionException(
        HandwritingRecognitionStatus.recognitionFailed,
        'Screen was closed.',
      );
    }
    final handwritingStrokes = filterHandwritingStrokes(allStrokes);
    if (handwritingStrokes.isEmpty) {
      throw const HandwritingRecognitionException(
        HandwritingRecognitionStatus.noHandwriting,
        'No handwriting detected. Write something on the canvas first.',
      );
    }
    if (_isBusy) {
      throw const HandwritingRecognitionException(
        HandwritingRecognitionStatus.recognitionFailed,
        'Recognition is already in progress.',
      );
    }

    _isBusy = true;
    try {
      final modelReady = await _runWithTimeout(
        _adapter.isModelDownloaded(languageCode),
      );
      if (!modelReady) {
        throw const HandwritingRecognitionException(
          HandwritingRecognitionStatus.modelMissing,
          'English language model is not downloaded yet.',
        );
      }

      final lines = groupStrokesIntoLines(handwritingStrokes);
      if (lines.isEmpty) {
        throw const HandwritingRecognitionException(
          HandwritingRecognitionStatus.noHandwriting,
          'No valid handwriting strokes detected.',
        );
      }

      final buffer = StringBuffer();
      List<String> topLineCandidates = const [];

      for (final line in lines) {
        if (_isDisposed || (isCancelled?.call() ?? false)) {
          throw const HandwritingRecognitionException(
            HandwritingRecognitionStatus.recognitionFailed,
            'Recognition cancelled.',
          );
        }

        final ink = buildInkFromStrokes(line);
        if (ink.strokes.isEmpty) continue;

        final context = (writingWidth > 0 && writingHeight > 0)
            ? mdir.DigitalInkRecognitionContext(
                preContext: buffer.isEmpty ? null : buffer.toString(),
                writingArea: mdir.WritingArea(
                  width: writingWidth,
                  height: writingHeight,
                ),
              )
            : null;

        final candidates = await _runWithTimeout(
          _adapter.recognize(languageCode, ink, context: context),
        );

        if (candidates.isNotEmpty) {
          final bestText = candidates.first.text.trim();
          if (bestText.isNotEmpty) {
            if (buffer.isNotEmpty) buffer.write('\n');
            buffer.write(bestText);
          }
          if (lines.length == 1) {
            topLineCandidates = candidates
                .map((c) => c.text.trim())
                .where((t) => t.isNotEmpty)
                .toSet()
                .take(4)
                .toList();
          }
        }
      }

      final recognizedText = buffer.toString().trim();
      if (recognizedText.isEmpty) {
        throw const HandwritingRecognitionException(
          HandwritingRecognitionStatus.noHandwriting,
          'No text recognized from handwriting.',
        );
      }

      return RecognitionResultData(
        text: recognizedText,
        candidates: topLineCandidates,
      );
    } on HandwritingRecognitionException {
      rethrow;
    } on TimeoutException {
      throw const HandwritingRecognitionException(
        HandwritingRecognitionStatus.recognitionFailed,
        'Handwriting recognition timed out after 25 seconds. Please try again.',
      );
    } on MissingPluginException {
      throw const HandwritingRecognitionException(
        HandwritingRecognitionStatus.recognitionFailed,
        'Handwriting recognition is only supported on Android/iOS devices.',
      );
    } on PlatformException catch (e) {
      throw HandwritingRecognitionException(
        HandwritingRecognitionStatus.recognitionFailed,
        _friendlyPlatformError(
          e,
          fallback: 'Could not recognize handwriting.',
        ),
      );
    } catch (e) {
      throw HandwritingRecognitionException(
        HandwritingRecognitionStatus.recognitionFailed,
        'Recognition failed: $e',
      );
    } finally {
      _isBusy = false;
    }
  }

  static String _friendlyPlatformError(
    PlatformException e, {
    required String fallback,
  }) {
    final msg = (e.message ?? e.code).toLowerCase();
    if (msg.contains('network') ||
        msg.contains('internet') ||
        msg.contains('offline') ||
        msg.contains('host')) {
      return 'No internet connection. Connect to download the English model.';
    }
    if (msg.contains('play services') ||
        msg.contains('gms') ||
        msg.contains('unavailable')) {
      return 'Google Play Services is unavailable or outdated on this device.';
    }
    if (msg.contains('not been downloaded') || msg.contains('model')) {
      return 'English language model is not ready. Please download it first.';
    }
    return e.message != null && e.message!.isNotEmpty
        ? '$fallback (${e.message})'
        : fallback;
  }

  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    for (final timer in List<Timer>.from(_activeTimers)) {
      timer.cancel();
    }
    _activeTimers.clear();
    await _adapter.close();
  }
}

class _StrokeBounds {
  final Stroke stroke;
  final int orderIndex;
  final double minY;
  final double maxY;

  const _StrokeBounds({
    required this.stroke,
    required this.orderIndex,
    required this.minY,
    required this.maxY,
  });
}
