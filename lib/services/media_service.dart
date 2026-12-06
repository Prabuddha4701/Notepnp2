import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

enum ExportImageFormat {
  png('PNG', 'png'),
  jpeg('JPEG', 'jpg');

  final String label;
  final String extension;
  const ExportImageFormat(this.label, this.extension);
}

/// Bridges image picking and Gallery-visible DCIM/Notepnp exports.
class MediaService {
  MediaService._();

  static const MethodChannel channel = MethodChannel('com.example.notepnp/media');

  /// Picks an image via the platform picker and copies it into app documents
  /// so embedded note images persist offline. Returns null if cancelled.
  static Future<String?> pickImage() async {
    final docsDir = await getApplicationDocumentsDirectory();
    final importDir = Directory('${docsDir.path}/imported_images');
    if (!await importDir.exists()) {
      await importDir.create(recursive: true);
    }

    try {
      final pickedPath = await channel.invokeMethod<String>(
        'pickImage',
        {'targetDir': importDir.path},
      );
      if (pickedPath == null || pickedPath.isEmpty) return null;
      return pickedPath;
    } on MissingPluginException {
      if (Platform.isAndroid) {
        throw StateError(
          'Native Android plugin not loaded. Please stop the app and perform a full rebuild (flutter run).',
        );
      }
      throw UnsupportedError(
        'Image picking is currently implemented for Android builds.',
      );
    }
  }

  /// Exports rendered PNG bytes to DCIM/Notepnp (converting to JPEG natively
  /// when [format] is [ExportImageFormat.jpeg]) so the Gallery app loads it.
  static Future<String> exportImage({
    required Uint8List pngBytes,
    required ExportImageFormat format,
    required String baseName,
    int jpegQuality = 92,
  }) async {
    final sanitizedBase = baseName
        .replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    final prefix = sanitizedBase.isEmpty ? 'Notepnp' : sanitizedBase;
    final fileName =
        '${prefix}_${DateTime.now().millisecondsSinceEpoch}.${format.extension}';

    try {
      final savedPath = await channel.invokeMethod<String>(
        'exportImage',
        {
          'pngBytes': pngBytes,
          'format': format.name,
          'fileName': fileName,
          'quality': jpegQuality,
        },
      );
      if (savedPath != null && savedPath.isNotEmpty) {
        return savedPath;
      }
    } on MissingPluginException {
      // Fallback for non-Android desktop/test environments without native handler.
    }

    final docsDir = await getApplicationDocumentsDirectory();
    final fallbackDir = Directory('${docsDir.path}/DCIM/Notepnp');
    if (!await fallbackDir.exists()) {
      await fallbackDir.create(recursive: true);
    }
    final fallbackFile = File('${fallbackDir.path}/$fileName');
    await fallbackFile.writeAsBytes(pngBytes);
    return fallbackFile.path;
  }

  /// Decodes a local image file into a [ui.Image] for canvas rendering/export.
  static Future<ui.Image?> decodeUiImage(String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    } catch (_) {
      return null;
    }
  }
}
