import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:hive/hive.dart';
import 'package:notepnp/models/canvas_image.dart';
import 'package:notepnp/models/note.dart';
import 'package:notepnp/models/strokes.dart';
import 'package:notepnp/services/handwriting_recognition_service.dart';
import 'package:notepnp/services/media_service.dart';
import 'package:notepnp/services/note_metadata_store.dart';
import 'package:notepnp/texteditor.dart';
import 'package:notepnp/theme/kitty_theme.dart';
import 'package:notepnp/utils/shape_assist.dart';
import 'package:notepnp/widgets/kitty_widgets.dart';
import 'package:notepnp/widgets/note_actions.dart';
import 'package:path_provider/path_provider.dart';

class Drawingscreen extends StatefulWidget {
  final DrawingNote? note;
  final String? fileName;
  final String? initialCollection;
  final HandwritingRecognitionService? recognitionService;

  const Drawingscreen({
    super.key,
    this.note,
    this.fileName,
    this.initialCollection,
    this.recognitionService,
  });

  @override
  State<Drawingscreen> createState() => _DrawingscreenState();
}

enum Drawingtool { pen, eraser, highliter, pan }

class _CanvasSnapshot {
  final List<Stroke> strokes;
  final List<CanvasImage> images;
  const _CanvasSnapshot(this.strokes, this.images);
}

class _DrawingscreenState extends State<Drawingscreen> {
  static const double _pageHeight = 800.0;
  static const int _maxHistorySteps = 50;
  static const double _imageMoveSensitivity = 1.5;
  static const double _imageResizeSensitivity = 1.5;

  static const Map<String, String> _languages = {
    'en-US': 'English (US)',
    'en-GB': 'English (UK)',
    'es-ES': 'Spanish',
    'fr-FR': 'French',
    'de-DE': 'German',
    'hi-IN': 'Hindi',
  };

  List<Stroke> _strokes = [];
  List<CanvasImage> _images = [];
  final Map<String, ui.Image> _decodedImages = {};
  String? _selectedImageId;
  List<CanvasImage>? _imageGestureStartSnapshot;
  Offset _lastLongPressOffset = Offset.zero;
  final List<_CanvasSnapshot> _undoStack = [];
  final List<_CanvasSnapshot> _redoStack = [];
  final List<Offset> _currentpoints = [];
  final List<int> _currentTimestamps = [];
  final TransformationController _transformController =
      TransformationController();

  static const Map<Drawingtool, List<double>> _toolStrokeWidths = {
    Drawingtool.pen: [1.0, 2.0, 4.5, 8.5],
    Drawingtool.highliter: [4.0, 7.0, 10.5],
  };
  static const Map<Drawingtool, List<String>> _toolStrokeLabels = {
    Drawingtool.pen: ['Thinnest', 'Small', 'Medium', 'Large'],
    Drawingtool.highliter: ['Small', 'Medium', 'Large'],
  };

  Color _penColor = Colors.black;
  Color _highlighterColor = const Color(0xFFFFEB3B);
  Color selectedColor = Colors.black;
  final Map<Drawingtool, int> _toolStrokeLevels = {
    Drawingtool.pen: 2,
    Drawingtool.highliter: 1,
  };
  late List<Color> _recentColors;
  bool _isdrawing = false;
  bool _isRecognizing = false;
  bool _didEraseInCurrentGesture = false;
  bool _hasUnsavedChanges = false;
  bool _isExiting = false;

  static const List<Color> _paperBgPresets = [
    Colors.white,
    Color(0xFFFFFDF5),
    Color(0xFFF3F8FF),
    Color(0xFFF2FBF5),
    Color(0xFFFFF4F6),
    Color(0xFF181C24),
    Color(0xFF121212),
    Color(0xFF1A2234),
  ];

  static const List<Color> _rulerColorPresets = [
    Color(0xFF607D8B),
    Color(0xFF3F51B5),
    Color(0xFF00897B),
    Color(0xFFE53935),
    Color(0xFF8E24AA),
    Color(0xFFFB8C00),
    Color(0xFF90A4AE),
    Color(0xFFCFD8DC),
  ];

  bool _shapeAssist = false;
  bool _stylusOnly = false;
  bool _toolbarCollapsed = false;
  bool _isDarkPaper = false;
  PaperTemplate _template = PaperTemplate.blank;
  GridSize _gridSize = GridSize.medium;
  Color? _paperBgColor;
  Color? _rulerColor;
  String _selectedLanguage = HandwritingRecognitionService.defaultEnglishLanguageCode;
  PointerDeviceKind? _activePointerKind;
  int? _activePointerId;
  int? _latestPointerTimestampMs;
  int? _lastRecordedTimestampMs;

  double _canvasheight = _pageHeight;
  int _canvasRevision = 0;
  Drawingtool selectedTool = Drawingtool.pen;

  late final HandwritingRecognitionService _recognitionService;
  late final bool _ownsRecognitionService;
  HandwritingRecognitionStatus _recognitionStatus =
      HandwritingRecognitionStatus.checkingModel;
  bool _recognitionCancelled = false;

  Color get _effectiveBgColor =>
      _paperBgColor ?? (_isDarkPaper ? const Color(0xFF181C24) : Colors.white);

  Color get _effectiveGuideColor =>
      _rulerColor ??
      (_isDarkPaper
          ? Colors.white.withValues(alpha: 0.14)
          : Colors.blueGrey.withValues(alpha: 0.20));

  Color get _effectiveDotColor =>
      _rulerColor ??
      (_isDarkPaper
          ? Colors.white.withValues(alpha: 0.26)
          : Colors.blueGrey.withValues(alpha: 0.36));

  Color get _effectiveMarginColor =>
      Colors.redAccent.withValues(alpha: _isDarkPaper ? 0.3 : 0.25);

  double get _activeStrokeWidth {
    final levels =
        _toolStrokeWidths[selectedTool] ?? _toolStrokeWidths[Drawingtool.pen]!;
    final levelIndex =
        (_toolStrokeLevels[selectedTool] ?? 1).clamp(0, levels.length - 1);
    return levels[levelIndex];
  }

  @override
  void initState() {
    super.initState();
    _recognitionService =
        widget.recognitionService ?? HandwritingRecognitionService();
    _ownsRecognitionService = widget.recognitionService == null;
    _recentColors = NoteMetadataStore.getRecentDrawingColors();
    final targetFile = widget.fileName ?? widget.note?.fileName;
    _template = NoteMetadataStore.getPaperTemplate(targetFile);
    _gridSize = NoteMetadataStore.getGridSize(targetFile);
    _isDarkPaper = NoteMetadataStore.isDarkPaper(targetFile);
    _paperBgColor = NoteMetadataStore.getPaperBgColor(targetFile);
    _rulerColor = NoteMetadataStore.getRulerColor(targetFile);
    if (_paperBgColor != null) {
      _isDarkPaper = _paperBgColor!.computeLuminance() < 0.4;
    }
    if (_isDarkPaper) {
      _penColor = Colors.white;
      selectedColor = Colors.white;
    }
    if (targetFile != null) {
      _loadNote();
    }
    _checkRecognitionModelAvailability();
  }

  Future<void> _checkRecognitionModelAvailability() async {
    if (mounted) {
      setState(() {
        _recognitionStatus = HandwritingRecognitionStatus.checkingModel;
      });
    }
    final ready = await _recognitionService.isModelDownloaded(
      languageCode: _selectedLanguage,
    );
    if (!mounted) return;
    setState(() {
      _recognitionStatus = ready
          ? HandwritingRecognitionStatus.modelReady
          : HandwritingRecognitionStatus.modelMissing;
    });
  }

  int _capturePointTimestampMs(Duration? sourceTimeStamp) {
    final rawMs = sourceTimeStamp?.inMilliseconds ?? _latestPointerTimestampMs;
    int ts = (rawMs != null && rawMs > 0)
        ? rawMs
        : DateTime.now().millisecondsSinceEpoch;
    if (_lastRecordedTimestampMs != null && ts <= _lastRecordedTimestampMs!) {
      ts = _lastRecordedTimestampMs! + 1;
    }
    _lastRecordedTimestampMs = ts;
    return ts;
  }

  List<int> _alignTimestampsForPoints(
    List<Offset> savedPoints,
    List<int> rawTimestamps,
  ) {
    if (savedPoints.isEmpty) return const [];
    if (rawTimestamps.length == savedPoints.length) {
      return List<int>.from(rawTimestamps);
    }
    if (rawTimestamps.isEmpty) return const [];
    final startTs = rawTimestamps.first;
    final endTs = math.max(rawTimestamps.last, startTs + savedPoints.length);
    if (savedPoints.length == 1) return [startTs];
    return List<int>.generate(savedPoints.length, (i) {
      final frac = i / (savedPoints.length - 1);
      return startTs + ((endTs - startTs) * frac).round();
    });
  }

  void _selectTool(Drawingtool tool) {
    setState(() {
      selectedTool = tool;
      if (tool == Drawingtool.highliter) {
        selectedColor = _highlighterColor;
      } else if (tool == Drawingtool.pen) {
        selectedColor = _penColor;
      }
    });
  }

  void _setActiveColor(Color color) {
    setState(() {
      selectedColor = color;
      if (selectedTool == Drawingtool.highliter) {
        _highlighterColor = color;
      } else {
        _penColor = color;
      }
    });
  }

  void _selectColorAndRecord(Color color) {
    _setActiveColor(color);
    NoteMetadataStore.recordRecentDrawingColor(color);
    setState(() {
      _recentColors = NoteMetadataStore.getRecentDrawingColors();
    });
  }

  void _syncInkForPaperBrightness(bool isDark) {
    _isDarkPaper = isDark;
    if (isDark && _penColor == Colors.black) {
      _penColor = Colors.white;
    } else if (!isDark && _penColor == Colors.white) {
      _penColor = Colors.black;
    }
    if (selectedTool != Drawingtool.highliter) {
      selectedColor = _penColor;
    }
  }

  void _toggleDarkPaper(bool val) {
    setState(() {
      _paperBgColor = null;
      _syncInkForPaperBrightness(val);
      _hasUnsavedChanges = true;
      _canvasRevision++;
    });
  }

  void _setPaperBgColor(Color? color) {
    setState(() {
      _paperBgColor = color;
      if (color != null) {
        _syncInkForPaperBrightness(color.computeLuminance() < 0.4);
      }
      _hasUnsavedChanges = true;
      _canvasRevision++;
    });
  }

  void _setRulerColor(Color? color) {
    setState(() {
      _rulerColor = color;
      _hasUnsavedChanges = true;
      _canvasRevision++;
    });
  }

  @override
  void dispose() {
    _recognitionCancelled = true;
    _transformController.dispose();
    for (final img in _decodedImages.values) {
      img.dispose();
    }
    _decodedImages.clear();
    if (_ownsRecognitionService) {
      _recognitionService.dispose();
    }
    super.dispose();
  }

  void _pushUndoSnapshot(
    List<Stroke> previousStrokes, [
    List<CanvasImage>? previousImages,
  ]) {
    _undoStack.add(
      _CanvasSnapshot(
        List<Stroke>.from(previousStrokes),
        List<CanvasImage>.from(previousImages ?? _images),
      ),
    );
    if (_undoStack.length > _maxHistorySteps) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  void _expandCanvasIfNeeded(double bottomY) {
    if (bottomY > _canvasheight && _canvasheight < _pageHeight * 20) {
      _canvasheight = (bottomY / _pageHeight).ceil() * _pageHeight;
      _canvasRevision++;
    }
  }

  void _applySnapshot(_CanvasSnapshot snap) {
    _strokes = snap.strokes;
    _images = snap.images;
    if (_selectedImageId != null &&
        !_images.any((img) => img.id == _selectedImageId)) {
      _selectedImageId = null;
    }
    _hasUnsavedChanges = true;
    _canvasRevision++;
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    setState(() {
      _redoStack.add(
        _CanvasSnapshot(
          List<Stroke>.from(_strokes),
          List<CanvasImage>.from(_images),
        ),
      );
      _applySnapshot(_undoStack.removeLast());
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    setState(() {
      _undoStack.add(
        _CanvasSnapshot(
          List<Stroke>.from(_strokes),
          List<CanvasImage>.from(_images),
        ),
      );
      _applySnapshot(_redoStack.removeLast());
    });
  }

  DrawingNote? _findExistingNote(Box<DrawingNote> box, String? targetFileName) {
    if (widget.note != null && widget.note!.isInBox) {
      return widget.note;
    }
    if (targetFileName == null) return null;
    for (final item in box.values) {
      if (item.fileName == targetFileName) {
        return item;
      }
    }
    return null;
  }

  Future<bool> _saveNote(String collection, String title) async {
    final existingBox = Hive.box<DrawingNote>('drawing_notes_box');
    final existingNote = _findExistingNote(
      existingBox,
      widget.fileName ?? widget.note?.fileName,
    );
    final fileName = existingNote?.fileName ??
        widget.fileName ??
        'canvas_${DateTime.now().millisecondsSinceEpoch}.json';

    try {
      final strokemap = _strokes
          .map(
            (stroke) => {
              'points': stroke.points
                  .map((p) => {'x': p.dx, 'y': p.dy})
                  .toList(),
              if (stroke.timestamps.isNotEmpty) 'timestamps': stroke.timestamps,
              'color': stroke.color.toARGB32(),
              'strokeWidth': stroke.strokeWidth,
              'isHighlighter': stroke.isHighlighter,
            },
          )
          .toList();

      final payload = _images.isEmpty
          ? strokemap
          : {
              'strokes': strokemap,
              'images': _images.map((img) => img.toJson()).toList(),
            };
      final jsonContent = jsonEncode(payload);
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/$fileName');
      await file.writeAsString(jsonContent);

      await Future.wait([
        NoteMetadataStore.setPaperTemplate(fileName, _template),
        NoteMetadataStore.setGridSize(fileName, _gridSize),
        NoteMetadataStore.setDarkPaper(fileName, _isDarkPaper),
        NoteMetadataStore.setPaperBgColor(fileName, _paperBgColor),
        NoteMetadataStore.setRulerColor(fileName, _rulerColor),
      ]);

      if (existingNote != null) {
        existingNote
          ..collection = collection
          ..title = title
          ..date = DateTime.now();
        await existingNote.save();
      } else {
        final newDrawingNote = DrawingNote(
          collection: collection,
          title: title,
          fileName: fileName,
          date: DateTime.now(),
        );
        await existingBox.add(newDrawingNote);
      }

      if (mounted) {
        setState(() {
          _hasUnsavedChanges = false;
        });
      }
      return true;
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save note: $err')),
        );
      }
      return false;
    }
  }

  Future<bool> _saveNoteDialogBox() async {
    final existingBox = Hive.box<DrawingNote>('drawing_notes_box');
    final existingNote = _findExistingNote(
      existingBox,
      widget.fileName ?? widget.note?.fileName,
    );
    final existingCollections = existingBox.values
        .map((n) => n.collection.trim())
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    const createNewKey = '__create_new_collection__';
    final initialCol =
        (existingNote?.collection ?? widget.initialCollection ?? '').trim();
    bool isCreatingNew = existingCollections.isEmpty ||
        (initialCol.isNotEmpty && !existingCollections.contains(initialCol));
    String selectedCollection = existingCollections.isEmpty
        ? createNewKey
        : (initialCol.isNotEmpty && existingCollections.contains(initialCol)
            ? initialCol
            : existingCollections.first);

    final collectionController = TextEditingController(
      text: isCreatingNew ? initialCol : '',
    );
    final titleController = TextEditingController(
      text: existingNote?.title ?? '',
    );

    bool didSave = false;
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (ctx, setDialogState) => AlertDialog(
              title: Text(
                existingNote != null ? 'Update Drawing' : 'Save Drawing',
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (existingCollections.isNotEmpty)
                      DropdownButtonFormField<String>(
                        initialValue:
                            isCreatingNew ? createNewKey : selectedCollection,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Collection / Notebook',
                        ),
                        items: [
                          for (final col in existingCollections)
                            DropdownMenuItem<String>(
                              value: col,
                              child: Row(
                                children: [
                                  const Icon(Icons.folder_outlined, size: 18),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      col,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          const DropdownMenuItem<String>(
                            value: createNewKey,
                            child: Row(
                              children: [
                                Icon(
                                  Icons.create_new_folder_outlined,
                                  size: 18,
                                ),
                                SizedBox(width: 8),
                                Text('Create new collection'),
                              ],
                            ),
                          ),
                        ],
                        onChanged: (value) {
                          if (value == null) return;
                          setDialogState(() {
                            if (value == createNewKey) {
                              isCreatingNew = true;
                            } else {
                              isCreatingNew = false;
                              selectedCollection = value;
                            }
                          });
                        },
                      ),
                    if (isCreatingNew) ...[
                      if (existingCollections.isNotEmpty)
                        const SizedBox(height: 10),
                      TextField(
                        controller: collectionController,
                        decoration: InputDecoration(
                          labelText: existingCollections.isEmpty
                              ? 'Collection / Notebook'
                              : 'New Collection Name',
                          hintText: 'e.g. Physics',
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: titleController,
                      decoration: const InputDecoration(
                        labelText: 'Title',
                        hintText: 'e.g. Lecture 3 Diagrams',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () async {
                    final title = titleController.text.trim();
                    if (title.isEmpty) return;

                    final collection = isCreatingNew
                        ? (collectionController.text.trim().isEmpty
                            ? 'General'
                            : collectionController.text.trim())
                        : selectedCollection;

                    final saved = await _saveNote(collection, title);
                    if (saved) {
                      didSave = true;
                      if (dialogContext.mounted) {
                        Navigator.of(dialogContext).pop();
                      }
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Drawing saved')),
                        );
                      }
                    }
                  },
                  child: const Text('Save'),
                ),
              ],
            ),
          );
        },
      );
    } finally {
      collectionController.dispose();
      titleController.dispose();
    }
    return didSave;
  }

  Future<void> _loadNote() async {
    final targetFileName = widget.fileName ?? widget.note?.fileName;
    if (targetFileName == null) return;

    try {
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/$targetFileName');

      if (!await file.exists()) return;

      final content = await file.readAsString();
      final decoded = jsonDecode(content);

      final List<dynamic> strokesJson;
      final List<dynamic> imagesJson;
      if (decoded is List<dynamic>) {
        strokesJson = decoded;
        imagesJson = const [];
      } else if (decoded is Map<String, dynamic>) {
        strokesJson = (decoded['strokes'] as List<dynamic>?) ?? const [];
        imagesJson = (decoded['images'] as List<dynamic>?) ?? const [];
      } else {
        strokesJson = const [];
        imagesJson = const [];
      }

      double maxY = _pageHeight;
      final loadedStrokes = strokesJson.map((stroke) {
        final pointsJson = stroke['points'] as List<dynamic>;
        final strokePoints = pointsJson.map((point) {
          final y = (point['y'] as num).toDouble();
          if (y + 100 > maxY) {
            maxY = ((y + 100) / _pageHeight).ceil() * _pageHeight;
          }
          return Offset(
            (point['x'] as num).toDouble(),
            y,
          );
        }).toList();

        final timestampsJson = stroke['timestamps'] as List<dynamic>?;
        final strokeTimestamps = timestampsJson != null
            ? timestampsJson.map((t) => (t as num).toInt()).toList()
            : const <int>[];

        return Stroke(
          points: strokePoints,
          timestamps: strokeTimestamps,
          color: Color(stroke['color'] as int),
          strokeWidth: (stroke['strokeWidth'] as num).toDouble(),
          isHighlighter: stroke['isHighlighter'] as bool? ?? false,
        );
      }).where((s) => s.points.isNotEmpty).toList();

      final loadedImages = <CanvasImage>[];
      for (final rawImg in imagesJson) {
        if (rawImg is Map) {
          final img = CanvasImage.fromJson(Map<String, dynamic>.from(rawImg));
          if (img.filePath.isNotEmpty) {
            loadedImages.add(img);
            final bottom = img.position.dy + img.size.height + 100;
            if (bottom > maxY) {
              maxY = (bottom / _pageHeight).ceil() * _pageHeight;
            }
          }
        }
      }

      final pathsToDecode = loadedImages
          .map((img) => img.filePath)
          .where((path) => !_decodedImages.containsKey(path))
          .toSet()
          .toList();
      if (pathsToDecode.isNotEmpty) {
        final decodedEntries = await Future.wait(
          pathsToDecode.map((path) async {
            final uiImg = await MediaService.decodeUiImage(path);
            return MapEntry(path, uiImg);
          }),
        );
        for (final entry in decodedEntries) {
          if (entry.value != null) {
            _decodedImages[entry.key] = entry.value!;
          }
        }
      }

      if (!mounted) return;
      setState(() {
        _strokes = loadedStrokes;
        _images = loadedImages;
        _canvasheight = maxY;
        _hasUnsavedChanges = false;
        _canvasRevision++;
      });
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load note: $err')),
        );
      }
    }
  }

  Future<void> _handleBackNavigation() async {
    if (_isExiting) return;
    if (!_hasUnsavedChanges) {
      _isExiting = true;
      if (mounted) Navigator.of(context).pop();
      return;
    }

    final existingBox = Hive.box<DrawingNote>('drawing_notes_box');
    final existingNote = _findExistingNote(
      existingBox,
      widget.fileName ?? widget.note?.fileName,
    );

    if (existingNote != null) {
      _isExiting = true;
      await _saveNote(existingNote.collection, existingNote.title);
      if (mounted) Navigator.of(context).pop();
      return;
    }

    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save changes?'),
        content: const Text(
          'You have unsaved strokes on this canvas.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('discard'),
            child: const Text('Discard'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('cancel'),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop('save'),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (!mounted || choice == null || choice == 'cancel') return;

    if (choice == 'discard') {
      _isExiting = true;
      Navigator.of(context).pop();
    } else if (choice == 'save') {
      final saved = await _saveNoteDialogBox();
      if (saved && mounted) {
        _isExiting = true;
        Navigator.of(context).pop();
      }
    }
  }

  List<Offset> _trySnapShape(List<Offset> raw) {
    return ShapeAssist.snapShape(raw);
  }

  CanvasImage? get _selectedImage {
    if (_selectedImageId == null) return null;
    for (final img in _images) {
      if (img.id == _selectedImageId) return img;
    }
    return null;
  }

  CanvasImage? _findImageAt(Offset position) {
    for (final img in _images.reversed) {
      final rect = Rect.fromLTWH(
        img.position.dx,
        img.position.dy,
        img.size.width,
        img.size.height,
      );
      if (rect.contains(position)) {
        return img;
      }
    }
    return null;
  }

  void _selectImageAt(Offset position) {
    final hit = _findImageAt(position);
    if (hit != null) {
      setState(() {
        _selectedImageId = hit.id;
      });
      return;
    }
    if (_selectedImageId != null) {
      setState(() {
        _selectedImageId = null;
      });
    }
  }

  void _updateSelectedImage(CanvasImage updated) {
    final idx = _images.indexWhere((img) => img.id == updated.id);
    if (idx == -1) return;
    setState(() {
      _images[idx] = updated;
      _expandCanvasIfNeeded(updated.position.dy + updated.size.height + 80);
      _hasUnsavedChanges = true;
      _canvasRevision++;
    });
  }

  void _moveImageByDelta(
    CanvasImage img,
    Offset rawDelta,
    double canvasWidth,
  ) {
    final scaled = rawDelta * _imageMoveSensitivity;
    final maxX = math.max(0.0, canvasWidth - img.size.width);
    final nextX = (img.position.dx + scaled.dx).clamp(0.0, maxX);
    final nextY = math.max(0.0, img.position.dy + scaled.dy);
    _updateSelectedImage(img.copyWith(position: Offset(nextX, nextY)));
  }

  void _resizeImageByDelta(
    CanvasImage img,
    Offset rawDelta,
    double canvasWidth,
  ) {
    final aspect = img.size.height == 0 ? 1.0 : img.size.width / img.size.height;
    final dx = rawDelta.dx;
    final dyAsWidth = rawDelta.dy * aspect;
    final dominant = dx.abs() >= dyAsWidth.abs() ? dx : dyAsWidth;
    final maxW = math.max(60.0, canvasWidth - img.position.dx);
    final nextW = (img.size.width + dominant * _imageResizeSensitivity)
        .clamp(48.0, maxW);
    final nextH = (nextW / aspect).clamp(48.0, 1200.0);
    _updateSelectedImage(img.copyWith(size: Size(nextW, nextH)));
  }

  void _moveSelectedImageToBack() {
    final current = _selectedImage;
    if (current == null) return;
    _pushUndoSnapshot(_strokes, _images);
    setState(() {
      _images.removeWhere((img) => img.id == current.id);
      _images.insert(0, current.copyWith(inFront: false));
      _selectedImageId = null;
      _hasUnsavedChanges = true;
      _canvasRevision++;
    });
  }

  void _moveSelectedImageToFront() {
    final current = _selectedImage;
    if (current == null) return;
    _pushUndoSnapshot(_strokes, _images);
    setState(() {
      _images.removeWhere((img) => img.id == current.id);
      _images.add(current.copyWith(inFront: true));
      _selectedImageId = null;
      _hasUnsavedChanges = true;
      _canvasRevision++;
    });
  }

  void _deleteSelectedImage() {
    if (_selectedImageId == null) return;
    _pushUndoSnapshot(_strokes, _images);
    setState(() {
      _images.removeWhere((img) => img.id == _selectedImageId);
      _selectedImageId = null;
      _hasUnsavedChanges = true;
      _canvasRevision++;
    });
  }

  Future<void> _importImageToCanvas() async {
    final viewportSize = MediaQuery.of(context).size;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final pickedPath = await MediaService.pickImage();
      if (pickedPath == null || !mounted) return;

      final uiImg = await MediaService.decodeUiImage(pickedPath);
      if (!mounted) return;
      if (uiImg == null) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Could not decode selected image')),
        );
        return;
      }

      final canvasWidth = viewportSize.width;
      final aspect = uiImg.height == 0 ? 1.0 : uiImg.width / uiImg.height;
      double targetWidth =
          math.min(canvasWidth * 0.65, 280.0).clamp(80.0, canvasWidth - 32.0);
      double targetHeight = targetWidth / aspect;
      if (targetHeight > 480.0) {
        targetHeight = 480.0;
        targetWidth = (targetHeight * aspect).clamp(60.0, canvasWidth - 32.0);
      } else if (targetHeight < 48.0) {
        targetHeight = 48.0;
        targetWidth = (targetHeight * aspect).clamp(60.0, canvasWidth - 32.0);
      }

      final matrix = _transformController.value;
      final scale = matrix.getMaxScaleOnAxis().clamp(0.5, 3.5);
      final translation = matrix.getTranslation();
      final maxCenterX = math.max(
        targetWidth / 2 + 12,
        canvasWidth - targetWidth / 2 - 12,
      );
      final centerX = ((viewportSize.width / 2 - translation.x) / scale)
          .clamp(targetWidth / 2 + 12, maxCenterX);
      final centerY = ((viewportSize.height * 0.36 - translation.y) / scale)
          .clamp(targetHeight / 2 + 16, _canvasheight - targetHeight / 2 - 16);

      final newImage = CanvasImage(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        filePath: pickedPath,
        position: Offset(
          centerX - targetWidth / 2,
          centerY - targetHeight / 2,
        ),
        size: Size(targetWidth, targetHeight),
      );

      _pushUndoSnapshot(_strokes, _images);
      setState(() {
        _decodedImages[pickedPath] = uiImg;
        _images.add(newImage);
        _selectedImageId = newImage.id;
        _expandCanvasIfNeeded(newImage.position.dy + newImage.size.height + 80);
        _hasUnsavedChanges = true;
        _canvasRevision++;
      });
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('Image import failed: $e')),
        );
      }
    }
  }

  Future<void> _showExportMenu() async {
    ExportImageFormat selectedFormat = ExportImageFormat.png;
    bool removeBackground = false;

    final result = await showModalBottomSheet<
        ({ExportImageFormat format, bool removeBackground})>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) {
        final palette = KittyPalette.of(sheetCtx);
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const KittyAvatar(size: 34, mood: KittyMood.happy),
                        const SizedBox(width: 10),
                        Text(
                          'Export Drawing',
                          style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Format',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (final format in ExportImageFormat.values) ...[
                          Expanded(
                            child: ChoiceChip(
                              label: Center(child: Text(format.label)),
                              selected: selectedFormat == format,
                              onSelected: (_) {
                                setSheetState(() {
                                  selectedFormat = format;
                                  if (format == ExportImageFormat.jpeg) {
                                    removeBackground = false;
                                  }
                                });
                              },
                            ),
                          ),
                          if (format != ExportImageFormat.values.last)
                            const SizedBox(width: 10),
                        ],
                      ],
                    ),
                    if (selectedFormat == ExportImageFormat.png) ...[
                      const SizedBox(height: 12),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Remove background'),
                        subtitle: const Text(
                          'Export PNG with a transparent background',
                        ),
                        value: removeBackground,
                        onChanged: (val) {
                          setSheetState(() {
                            removeBackground = val;
                          });
                        },
                      ),
                    ],
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: palette.secondaryBackground,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: palette.borderColor),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.photo_library_outlined,
                            size: 18,
                            color: palette.deepGinger,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Saves to DCIM/Notepnp (visible in Gallery)',
                              style: Theme.of(ctx).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(sheetCtx).pop(),
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: () => Navigator.of(sheetCtx).pop((
                            format: selectedFormat,
                            removeBackground: removeBackground,
                          )),
                          icon: const Icon(Icons.download_outlined),
                          label: Text('Export ${selectedFormat.label}'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (result != null && mounted) {
      await _exportCanvas(
        format: result.format,
        removeBackground: result.removeBackground,
      );
    }
  }

  Future<void> _exportCanvas({
    required ExportImageFormat format,
    required bool removeBackground,
  }) async {
    try {
      final canvasWidth = MediaQuery.of(context).size.width;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);

      final paintBg = !(format == ExportImageFormat.png && removeBackground);
      final painter = Notecanvas(
        _strokes,
        const [],
        selectedColor,
        _activeStrokeWidth,
        images: _images,
        decodedImages: _decodedImages,
        paintBackground: paintBg,
        template: _template,
        gridSize: _gridSize,
        isDarkPaper: _isDarkPaper,
        paperBgColor: _paperBgColor,
        rulerColor: _rulerColor,
      );
      painter.paint(canvas, Size(canvasWidth, _canvasheight));

      final picture = recorder.endRecording();
      final img = await picture.toImage(
        canvasWidth.toInt().clamp(1, 4096),
        _canvasheight.toInt().clamp(1, 16000),
      );
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      picture.dispose();
      if (byteData == null) return;

      final pngBytes = byteData.buffer.asUint8List();
      final savedPath = await MediaService.exportImage(
        pngBytes: pngBytes,
        format: format,
        baseName: widget.note?.title ?? 'Notepnp',
      );

      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Exported as ${format.label}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const KittySuccess(
                message: 'Saved to Gallery (DCIM/Notepnp)',
                size: 34,
              ),
              const SizedBox(height: 12),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: Container(
                    decoration: BoxDecoration(
                      color: removeBackground
                          ? KittyPalette.of(ctx).secondaryBackground
                          : null,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: KittyPalette.of(ctx).borderColor,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(pngBytes, fit: BoxFit.contain),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Saved to:\n$savedPath',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    }
  }

  Future<void> _switchLanguage(String langCode) async {
    if (_selectedLanguage == langCode) return;
    setState(() {
      _selectedLanguage = langCode;
    });
    await _checkRecognitionModelAvailability();
  }

  Future<bool> _promptDownloadEnglishModel() async {
    final languageName = _languages[_selectedLanguage] ?? _selectedLanguage;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Download Language Model'),
        content: Text(
          '$languageName handwriting recognition requires downloading the offline Digital Ink model (~20 MB). An internet connection is needed for this first-time download; afterwards, recognition works offline.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            icon: const Icon(Icons.download),
            label: const Text('Download'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<T?> _runWithProgressDialog<T>({
    required String title,
    required String message,
    required Future<T> Function() task,
  }) async {
    final navigator = Navigator.of(context);
    late final DialogRoute<void> route;
    route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text(title),
          content: KittyLoading(message: message, size: 52),
          actions: [
            TextButton(
              onPressed: () {
                _recognitionCancelled = true;
                if (route.isActive) {
                  navigator.removeRoute(route);
                }
                if (mounted) {
                  setState(() => _isRecognizing = false);
                }
              },
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );

    navigator.push(route);
    try {
      return await task();
    } finally {
      if (route.isActive) {
        navigator.removeRoute(route);
      }
    }
  }

  Future<bool> _runDownloadModelWithProgress() async {
    if (!mounted) return false;
    _recognitionCancelled = false;
    setState(() {
      _isRecognizing = true;
      _recognitionStatus = HandwritingRecognitionStatus.downloadingModel;
    });

    try {
      await _runWithProgressDialog<void>(
        title: 'Downloading English Model',
        message: HandwritingRecognitionService.statusLabel(
          HandwritingRecognitionStatus.downloadingModel,
        ),
        task: () => _recognitionService.downloadModel(
          languageCode: _selectedLanguage,
        ),
      );
      if (_recognitionCancelled || !mounted) {
        return false;
      }
      setState(() {
        _isRecognizing = false;
        _recognitionStatus = HandwritingRecognitionStatus.modelReady;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Model ready · Offline recognition enabled'),
        ),
      );
      return true;
    } on HandwritingRecognitionException catch (err) {
      if (!mounted || _recognitionCancelled) return false;
      setState(() {
        _isRecognizing = false;
        _recognitionStatus = err.status;
      });
      final retry = await showDialog<bool>(
        context: context,
        builder: (errCtx) => AlertDialog(
          title: const Text('Model Download Failed'),
          content: KittyError(message: err.message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(errCtx).pop(false),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(errCtx).pop(true),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
      if (retry == true && mounted) {
        return _runDownloadModelWithProgress();
      }
      return false;
    } finally {
      if (mounted) {
        setState(() {
          _isRecognizing = false;
        });
      }
    }
  }

  Future<void> recoganizrDrawing(List<Stroke> allStrokes) async {
    if (_isRecognizing || _recognitionService.isBusy) return;

    final handwritingStrokes =
        HandwritingRecognitionService.filterHandwritingStrokes(allStrokes);
    if (handwritingStrokes.isEmpty) {
      setState(() {
        _recognitionStatus = HandwritingRecognitionStatus.noHandwriting;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No handwriting detected. Draw some handwriting first.'),
          ),
        );
      }
      return;
    }

    _recognitionCancelled = false;
    final hasModel = await _recognitionService.isModelDownloaded(
      languageCode: _selectedLanguage,
    );
    if (!mounted) return;

    if (!hasModel) {
      setState(() {
        _recognitionStatus = HandwritingRecognitionStatus.modelMissing;
      });
      final wantsDownload = await _promptDownloadEnglishModel();
      if (!wantsDownload || !mounted) return;
      final downloaded = await _runDownloadModelWithProgress();
      if (!downloaded || !mounted || _recognitionCancelled) return;
    } else {
      setState(() {
        _recognitionStatus = HandwritingRecognitionStatus.modelReady;
      });
    }

    setState(() {
      _isRecognizing = true;
      _recognitionStatus = HandwritingRecognitionStatus.recognizing;
    });

    try {
      final canvasWidth = MediaQuery.of(context).size.width;
      final result = await _runWithProgressDialog<RecognitionResultData>(
        title: 'Handwriting Recognition',
        message: HandwritingRecognitionService.statusLabel(
          HandwritingRecognitionStatus.recognizing,
        ),
        task: () => _recognitionService.recognizeStrokes(
          handwritingStrokes,
          languageCode: _selectedLanguage,
          writingWidth: canvasWidth,
          writingHeight: _canvasheight,
          isCancelled: () => _recognitionCancelled || !mounted,
        ),
      );

      if (_recognitionCancelled || !mounted || result == null) return;

      setState(() {
        _isRecognizing = false;
        _recognitionStatus = HandwritingRecognitionStatus.completed;
      });

      await _showRecognizedTextSheet(result);
    } on HandwritingRecognitionException catch (err) {
      if (!mounted || _recognitionCancelled) return;
      setState(() {
        _isRecognizing = false;
        _recognitionStatus = err.status;
      });
      if (err.status == HandwritingRecognitionStatus.noHandwriting) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(err.message)),
        );
      } else {
        final retry = await showDialog<bool>(
          context: context,
          builder: (errCtx) => AlertDialog(
            title: const Text('Recognition Failed'),
            content: KittyError(message: err.message),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(errCtx).pop(false),
                child: const Text('Close'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(errCtx).pop(true),
                child: const Text('Retry'),
              ),
            ],
          ),
        );
        if (retry == true && mounted) {
          await recoganizrDrawing(allStrokes);
        }
      }
    } catch (err) {
      if (!mounted || _recognitionCancelled) return;
      setState(() {
        _isRecognizing = false;
        _recognitionStatus = HandwritingRecognitionStatus.recognitionFailed;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Recognition failed: $err')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isRecognizing = false;
        });
      }
    }
  }

  Future<void> _showRecognizedTextSheet(RecognitionResultData result) async {
    bool shouldRetry = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => _RecognizedTextSheet(
        result: result,
        languageLabel: _languages[_selectedLanguage] ?? _selectedLanguage,
        collection:
            widget.note?.collection ?? widget.initialCollection ?? 'General',
        onCopy: (text) async {
          await Clipboard.setData(ClipboardData(text: text));
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Copied to clipboard')),
            );
          }
        },
        onAddTasks: (linesCount) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Added $linesCount task(s) to Study Tasks'),
              ),
            );
          }
        },
        onRetry: () {
          shouldRetry = true;
        },
        onOpenInEditor: (text) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => TextEditorContainer(
                initialText: text,
                initialCollection:
                    widget.note?.collection ?? widget.initialCollection,
              ),
            ),
          );
        },
      ),
    );
    if (shouldRetry && mounted) {
      await recoganizrDrawing(_strokes);
    }
  }

  void _eraseNear(Offset position) {
    const double radius = 18.0;
    final strokesToRemove = _strokes.where((stroke) {
      return stroke.points.any(
        (point) => (point - position).distance <= radius,
      );
    }).toList();

    if (strokesToRemove.isNotEmpty) {
      if (!_didEraseInCurrentGesture) {
        _pushUndoSnapshot(_strokes);
        _didEraseInCurrentGesture = true;
      }
      _strokes.removeWhere((stroke) => strokesToRemove.contains(stroke));
      _hasUnsavedChanges = true;
      _canvasRevision++;
    }
  }

  bool _canDrawWithPointer(PointerDeviceKind? kind) {
    if (!_stylusOnly) return true;
    return kind == PointerDeviceKind.stylus ||
        kind == PointerDeviceKind.invertedStylus;
  }

  Widget _buildTemplatePreviewTile(
    PaperTemplate template, {
    double previewWidth = 44,
    double previewHeight = 30,
    VoidCallback? onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final isSelected = _template == template;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap ??
          () {
            setState(() {
              _template = template;
              _hasUnsavedChanges = true;
              _canvasRevision++;
            });
          },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: previewWidth,
              height: previewHeight,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isSelected ? scheme.primary : scheme.outlineVariant,
                  width: isSelected ? 2 : 1,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: CustomPaint(
                  size: Size(previewWidth, previewHeight),
                  painter: _TemplatePreviewPainter(
                    template: template,
                    gridSize: _gridSize,
                    bgColor: _effectiveBgColor,
                    guideColor: _effectiveGuideColor,
                    dotColor: _effectiveDotColor,
                    marginColor: _effectiveMarginColor,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              template.label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? scheme.primary : scheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPaperColorCustomizerDialog({
    required String title,
    required Color? currentCustomColor,
    required Color effectiveColor,
    required List<Color> presets,
    required ValueChanged<Color?> onColorSelected,
  }) async {
    Color pickerColor = effectiveColor;
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final scheme = Theme.of(ctx).colorScheme;
          return AlertDialog(
            title: Text(title),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Default'),
                        selected: currentCustomColor == null,
                        onSelected: (_) {
                          onColorSelected(null);
                          Navigator.of(dialogCtx).pop();
                        },
                      ),
                      for (final preset in presets)
                        GestureDetector(
                          onTap: () {
                            onColorSelected(preset);
                            Navigator.of(dialogCtx).pop();
                          },
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: preset,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: currentCustomColor?.toARGB32() ==
                                        preset.toARGB32()
                                    ? scheme.primary
                                    : scheme.outlineVariant,
                                width: currentCustomColor?.toARGB32() ==
                                        preset.toARGB32()
                                    ? 2.5
                                    : 1,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  ColorPicker(
                    pickerColor: pickerColor,
                    onColorChanged: (color) {
                      setDialogState(() => pickerColor = color);
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  onColorSelected(pickerColor);
                  Navigator.of(dialogCtx).pop();
                },
                child: const Text('Apply'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildColorPresetSection({
    required BuildContext ctx,
    required String label,
    required Color? customColor,
    required Color effectiveColor,
    required List<Color> presets,
    required VoidCallback onCustomTap,
    required ValueChanged<Color?> onSelect,
  }) {
    final scheme = Theme.of(ctx).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ChoiceChip(
              label: const Text('Default'),
              selected: customColor == null,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => onSelect(null),
            ),
            for (final preset in presets)
              InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => onSelect(preset),
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: preset,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: customColor?.toARGB32() == preset.toARGB32()
                          ? scheme.primary
                          : scheme.outlineVariant,
                      width:
                          customColor?.toARGB32() == preset.toARGB32() ? 2.5 : 1,
                    ),
                  ),
                ),
              ),
            ActionChip(
              avatar: Icon(
                Icons.colorize,
                size: 16,
                color: effectiveColor.computeLuminance() < 0.4
                    ? scheme.primary
                    : null,
              ),
              label: const Text('Custom'),
              visualDensity: VisualDensity.compact,
              onPressed: onCustomTap,
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _showTemplateAndOptionsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Paper & Canvas Options',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'Paper Template',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: PaperTemplate.values.map((t) {
                    return _buildTemplatePreviewTile(
                      t,
                      previewWidth: 66,
                      previewHeight: 46,
                      onTap: () {
                        setState(() {
                          _template = t;
                          _hasUnsavedChanges = true;
                          _canvasRevision++;
                        });
                        setSheetState(() {});
                      },
                    );
                  }).toList(),
                ),
                if (_template == PaperTemplate.grid) ...[
                  const SizedBox(height: 18),
                  const Text(
                    'Grid Size',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: GridSize.values.map((size) {
                      return ChoiceChip(
                        label: Text(size.label),
                        selected: _gridSize == size,
                        onSelected: (_) {
                          setState(() {
                            _gridSize = size;
                            _hasUnsavedChanges = true;
                            _canvasRevision++;
                          });
                          setSheetState(() {});
                        },
                      );
                    }).toList(),
                  ),
                ],
                const Divider(height: 32),
                _buildColorPresetSection(
                  ctx: ctx,
                  label: 'Background Color',
                  customColor: _paperBgColor,
                  effectiveColor: _effectiveBgColor,
                  presets: _paperBgPresets,
                  onSelect: (color) {
                    _setPaperBgColor(color);
                    setSheetState(() {});
                  },
                  onCustomTap: () async {
                    await _showPaperColorCustomizerDialog(
                      title: 'Background Color',
                      currentCustomColor: _paperBgColor,
                      effectiveColor: _effectiveBgColor,
                      presets: _paperBgPresets,
                      onColorSelected: _setPaperBgColor,
                    );
                    setSheetState(() {});
                  },
                ),
                const Divider(height: 32),
                _buildColorPresetSection(
                  ctx: ctx,
                  label: 'Ruler Color',
                  customColor: _rulerColor,
                  effectiveColor: _effectiveGuideColor,
                  presets: _rulerColorPresets,
                  onSelect: (color) {
                    _setRulerColor(color);
                    setSheetState(() {});
                  },
                  onCustomTap: () async {
                    await _showPaperColorCustomizerDialog(
                      title: 'Ruler Color',
                      currentCustomColor: _rulerColor,
                      effectiveColor: _effectiveGuideColor,
                      presets: _rulerColorPresets,
                      onColorSelected: _setRulerColor,
                    );
                    setSheetState(() {});
                  },
                ),
                const Divider(height: 28),
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(vertical: 4),
                  title: const Text('Dark Paper'),
                  subtitle: const Text('Easier on the eyes at night'),
                  value: _isDarkPaper,
                  onChanged: (val) {
                    _toggleDarkPaper(val);
                    setSheetState(() {});
                  },
                ),
                const SizedBox(height: 4),
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(vertical: 4),
                  title: const Text('Stylus-Only Draw Mode'),
                  subtitle: const Text('Ignore finger touch while writing'),
                  value: _stylusOnly,
                  onChanged: (val) {
                    setState(() => _stylusOnly = val);
                    setSheetState(() {});
                  },
                ),
                const Divider(height: 28),
                const Text(
                  'Handwriting Recognition Language',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _languages.entries.map((e) {
                    return ChoiceChip(
                      label: Text(e.value),
                      selected: _selectedLanguage == e.key,
                      onSelected: (_) async {
                        await _switchLanguage(e.key);
                        if (ctx.mounted) setSheetState(() {});
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(
                      _recognitionStatus ==
                              HandwritingRecognitionStatus.modelReady
                          ? Icons.check_circle_outline
                          : Icons.cloud_download_outlined,
                      size: 18,
                      color: _recognitionStatus ==
                              HandwritingRecognitionStatus.modelReady
                          ? Theme.of(ctx).colorScheme.primary
                          : Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        HandwritingRecognitionService.statusLabel(
                          _recognitionStatus,
                        ),
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                    ),
                    if (_recognitionStatus !=
                        HandwritingRecognitionStatus.modelReady)
                      TextButton(
                        onPressed: _isRecognizing
                            ? null
                            : () async {
                                await _runDownloadModelWithProgress();
                                if (ctx.mounted) setSheetState(() {});
                              },
                        child: const Text('Download'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPanMode = selectedTool == Drawingtool.pan;
    final canvasWidth = MediaQuery.of(context).size.width;
    final fileName = widget.fileName ?? widget.note?.fileName;

    return PopScope(
      canPop: !_hasUnsavedChanges || _isExiting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleBackNavigation();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.note?.title ?? "Drawing Canvas"),
          actions: [
            IconButton(
              tooltip: 'Reset Zoom',
              onPressed: () {
                _transformController.value = Matrix4.identity();
              },
              icon: const Icon(Icons.center_focus_weak),
            ),
            IconButton(
              tooltip: 'Add page',
              onPressed: () {
                setState(() {
                  _canvasheight += _pageHeight;
                  _hasUnsavedChanges = true;
                  _canvasRevision++;
                });
              },
              icon: const Icon(Icons.note_add_outlined),
            ),
            IconButton(
              tooltip: 'Handwriting to text',
              onPressed:
                  _isRecognizing ? null : () => recoganizrDrawing(_strokes),
              icon: _isRecognizing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.text_fields),
            ),
            IconButton(
              tooltip: 'Save note',
              onPressed: _saveNoteDialogBox,
              icon: const Icon(Icons.save_outlined),
            ),
            PopupMenuButton<String>(
              onSelected: (value) async {
                if (value == 'options') {
                  await _showTemplateAndOptionsSheet();
                } else if (value == 'export') {
                  await _showExportMenu();
                } else if (value == 'tags' && fileName != null) {
                  await showEditTagsDialog(context, fileName);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'options',
                  child: Text('Paper & Canvas Options'),
                ),
                const PopupMenuItem(
                  value: 'export',
                  child: Text('Export'),
                ),
                if (fileName != null)
                  const PopupMenuItem(
                    value: 'tags',
                    child: Text('Edit Tags'),
                  ),
              ],
            ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, constraints) {
            return Stack(
              children: [
                InteractiveViewer(
              transformationController: _transformController,
              constrained: false,
              panEnabled: isPanMode,
              scaleEnabled: isPanMode,
              minScale: 0.5,
              maxScale: 3.5,
              boundaryMargin: const EdgeInsets.all(120),
              child: Listener(
                onPointerDown: (event) {
                  _activePointerKind = event.kind;
                  _activePointerId = event.pointer;
                  _latestPointerTimestampMs = event.timeStamp.inMilliseconds;
                },
                onPointerMove: (event) {
                  if (event.pointer == _activePointerId) {
                    _latestPointerTimestampMs = event.timeStamp.inMilliseconds;
                  }
                },
                child: SizedBox(
                  width: canvasWidth,
                  height: _canvasheight,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: GestureDetector(
                          onTapUp: (details) {
                            if (isPanMode) {
                              _selectImageAt(details.localPosition);
                            } else if (_selectedImageId != null) {
                              setState(() {
                                _selectedImageId = null;
                              });
                            }
                          },
                          onLongPressStart: (details) {
                            final hit = _findImageAt(details.localPosition);
                            if (hit == null) return;
                            HapticFeedback.selectionClick();
                            _imageGestureStartSnapshot =
                                List<CanvasImage>.from(_images);
                            _lastLongPressOffset = Offset.zero;
                            setState(() {
                              _selectedImageId = hit.id;
                            });
                          },
                          onLongPressMoveUpdate: (details) {
                            final current = _selectedImage;
                            if (current == null ||
                                _imageGestureStartSnapshot == null) {
                              return;
                            }
                            final stepDelta = details.offsetFromOrigin -
                                _lastLongPressOffset;
                            _lastLongPressOffset = details.offsetFromOrigin;
                            _moveImageByDelta(current, stepDelta, canvasWidth);
                          },
                          onLongPressEnd: (_) {
                            if (_imageGestureStartSnapshot != null) {
                              _pushUndoSnapshot(
                                _strokes,
                                _imageGestureStartSnapshot,
                              );
                              _imageGestureStartSnapshot = null;
                              _lastLongPressOffset = Offset.zero;
                            }
                          },
                          onPanStart: isPanMode
                              ? null
                              : (details) {
                                  if (!_canDrawWithPointer(
                                      _activePointerKind)) {
                                    return;
                                  }
                                  setState(() {
                                    _selectedImageId = null;
                                    _didEraseInCurrentGesture = false;
                                    if (selectedTool == Drawingtool.eraser) {
                                      _isdrawing = true;
                                      _eraseNear(details.localPosition);
                                      return;
                                    }
                                    _currentpoints.clear();
                                    _currentTimestamps.clear();
                                    _currentpoints.add(details.localPosition);
                                    _currentTimestamps.add(
                                      _capturePointTimestampMs(
                                        details.sourceTimeStamp,
                                      ),
                                    );
                                    _isdrawing = true;
                                    _canvasRevision++;
                                  });
                                },
                          onPanUpdate: isPanMode
                              ? null
                              : (details) {
                                  if (!_canDrawWithPointer(
                                      _activePointerKind)) {
                                    return;
                                  }
                                  setState(() {
                                    if (selectedTool == Drawingtool.eraser) {
                                      _eraseNear(details.localPosition);
                                    } else {
                                      _currentpoints.add(details.localPosition);
                                      _currentTimestamps.add(
                                        _capturePointTimestampMs(
                                          details.sourceTimeStamp,
                                        ),
                                      );
                                      _expandCanvasIfNeeded(
                                        details.localPosition.dy + 50,
                                      );
                                      _canvasRevision++;
                                    }
                                  });
                                },
                          onPanEnd: isPanMode
                              ? null
                              : (_) {
                                  if (!_canDrawWithPointer(
                                      _activePointerKind)) {
                                    return;
                                  }
                                  setState(() {
                                    _isdrawing = false;
                                    _didEraseInCurrentGesture = false;
                                    if (selectedTool != Drawingtool.eraser &&
                                        _currentpoints.isNotEmpty) {
                                      final pointsToSave = _shapeAssist &&
                                              selectedTool == Drawingtool.pen
                                          ? _trySnapShape(
                                              List<Offset>.from(_currentpoints),
                                            )
                                          : List<Offset>.from(_currentpoints);
                                      final timestampsToSave =
                                          _alignTimestampsForPoints(
                                        pointsToSave,
                                        _currentTimestamps,
                                      );
                                      _pushUndoSnapshot(_strokes);
                                      _strokes.add(
                                        Stroke(
                                          points: pointsToSave,
                                          timestamps: timestampsToSave,
                                          color: selectedColor,
                                          strokeWidth: _activeStrokeWidth,
                                          isHighlighter: selectedTool ==
                                              Drawingtool.highliter,
                                        ),
                                      );
                                      _hasUnsavedChanges = true;
                                    }
                                    _currentpoints.clear();
                                    _currentTimestamps.clear();
                                    _canvasRevision++;
                                  });
                                },
                          child: RepaintBoundary(
                            child: CustomPaint(
                              size: Size(canvasWidth, _canvasheight),
                              painter: Notecanvas(
                                _strokes,
                                _currentpoints,
                                selectedColor,
                                _activeStrokeWidth,
                                isHighlighter:
                                    selectedTool == Drawingtool.highliter,
                                images: _images,
                                decodedImages: _decodedImages,
                                template: _template,
                                gridSize: _gridSize,
                                isDarkPaper: _isDarkPaper,
                                paperBgColor: _paperBgColor,
                                rulerColor: _rulerColor,
                                revision: _canvasRevision,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (_selectedImage != null)
                        _buildSelectedImageOverlay(
                          _selectedImage!,
                          canvasWidth,
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              top: 16,
              right: 18,
              child: AnimatedOpacity(
                opacity: _isdrawing ? 0.0 : 1.0,
                duration: const Duration(milliseconds: 200),
                child: IgnorePointer(
                  ignoring: _isdrawing,
                  child: _buildToolbar(),
                ),
              ),
            ),
            Positioned(
              top: 8,
              bottom: 8,
              right: 2,
              child: AnimatedOpacity(
                opacity: _isdrawing ? 0.0 : 1.0,
                duration: const Duration(milliseconds: 200),
                child: IgnorePointer(
                  ignoring: _isdrawing,
                  child: _CanvasScrollbar(
                    transformController: _transformController,
                    contentHeight: _canvasheight,
                    viewportHeight: constraints.maxHeight,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
      ),
    );
  }

  Widget _buildPaperTemplateButton(ColorScheme scheme) {
    return IconButton(
      tooltip: 'Paper & Canvas Options',
      onPressed: _showTemplateAndOptionsSheet,
      icon: Container(
        width: 26,
        height: 20,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: scheme.outline, width: 1.2),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: CustomPaint(
            size: const Size(26, 20),
            painter: _TemplatePreviewPainter(
              template: _template,
              gridSize: _gridSize,
              bgColor: _effectiveBgColor,
              guideColor: _effectiveGuideColor,
              dotColor: _effectiveDotColor,
              marginColor: _effectiveMarginColor,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStrokeWidthSelector(Drawingtool tool, ColorScheme scheme) {
    final labels = _toolStrokeLabels[tool] ?? const ['Small', 'Medium', 'Large'];
    final currentLevel =
        (_toolStrokeLevels[tool] ?? 1).clamp(0, labels.length - 1);
    final toolLabel = switch (tool) {
      Drawingtool.pen => 'Pen',
      Drawingtool.highliter => 'Highlighter',
      Drawingtool.eraser => 'Eraser',
      Drawingtool.pan => 'Pan',
    };
    final dotSizes = labels.length == 4
        ? const [3.5, 6.5, 10.5, 15.0]
        : const [6.0, 10.0, 15.0];
    final dotColor = tool == Drawingtool.eraser
        ? scheme.onSurfaceVariant
        : (selectedColor.computeLuminance() > 0.85 &&
                scheme.brightness == Brightness.light)
            ? scheme.onSurface
            : selectedColor;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 3),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.38),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: scheme.primary.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(labels.length, (level) {
          final isSelected = currentLevel == level;
          return Tooltip(
            message: '$toolLabel size: ${labels[level]}',
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                setState(() {
                  _toolStrokeLevels[tool] = level;
                });
              },
              child: Container(
                width: 30,
                height: 22,
                decoration: BoxDecoration(
                  color: isSelected
                      ? scheme.primary.withValues(alpha: 0.18)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: isSelected
                      ? Border.all(color: scheme.primary, width: 1.5)
                      : null,
                ),
                alignment: Alignment.center,
                child: Container(
                  width: dotSizes[level],
                  height: dotSizes[level],
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: scheme.outline.withValues(alpha: 0.4),
                      width: 0.6,
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildColorPopupButton() {
    return PopupMenuButton<String>(
      tooltip: 'Color picker',
      padding: const EdgeInsets.all(8),
      icon: Icon(Icons.color_lens, color: selectedColor),
      onSelected: (value) {
        if (value == 'custom') {
          showMoreDialog();
        }
      },
      itemBuilder: (_) => [
        _RecentColorsPopupEntry(
          colors: _recentColors,
          selectedColor: selectedColor,
          onColorSelected: _selectColorAndRecord,
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
          value: 'custom',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.palette_outlined, size: 20),
              SizedBox(width: 10),
              Text('Choose new color'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildToolbar() {
    final scheme = Theme.of(context).colorScheme;
    final defaultInk = _isDarkPaper ? Colors.white : Colors.black;
    final quickColors = selectedTool == Drawingtool.highliter
        ? const [
            Color(0xFFFFEB3B),
            Color(0xFF69F0AE),
            Color(0xFFFF80AB),
          ]
        : [
            defaultInk,
            Colors.red,
            Colors.blue,
          ];
    final maxToolbarHeight = MediaQuery.of(context).size.height - 120;

    final palette = KittyPalette.of(context);
    return Material(
      elevation: 2,
      color: palette.cream.withValues(alpha: 0.96),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: palette.borderColor, width: 1),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: maxToolbarHeight > 160 ? maxToolbarHeight : 160,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: IconButtonTheme(
            data: IconButtonThemeData(
              style: IconButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
              _buildPaperTemplateButton(scheme),
              IconButton(
                tooltip:
                    _toolbarCollapsed ? 'Expand toolbar' : 'Collapse toolbar',
                onPressed: () {
                  setState(() {
                    _toolbarCollapsed = !_toolbarCollapsed;
                  });
                },
                icon: Icon(
                  _toolbarCollapsed ? Icons.expand_more : Icons.expand_less,
                ),
              ),
              if (!_toolbarCollapsed) ...[
                IconButton(
                  tooltip: 'Undo',
                  onPressed: _undoStack.isEmpty ? null : _undo,
                  icon: const Icon(Icons.undo),
                ),
                IconButton(
                  tooltip: 'Redo',
                  onPressed: _redoStack.isEmpty ? null : _redo,
                  icon: const Icon(Icons.redo),
                ),
                _buildColorPopupButton(),
                for (final color in quickColors)
                  IconButton(
                    onPressed: () => _selectColorAndRecord(color),
                    icon: Icon(
                      Icons.circle,
                      color: color,
                      size: selectedColor == color ? 24 : 18,
                    ),
                  ),
                IconButton(
                  tooltip: 'Pen',
                  color: selectedTool == Drawingtool.pen ? scheme.primary : null,
                  onPressed: () => _selectTool(Drawingtool.pen),
                  icon: const Icon(Icons.edit),
                ),
                if (selectedTool == Drawingtool.pen)
                  _buildStrokeWidthSelector(Drawingtool.pen, scheme),
                IconButton(
                  tooltip: 'Highlighter',
                  color: selectedTool == Drawingtool.highliter
                      ? scheme.primary
                      : null,
                  onPressed: () => _selectTool(Drawingtool.highliter),
                  icon: const _ToolIconGlyph(kind: _ToolIconKind.highlighter),
                ),
                if (selectedTool == Drawingtool.highliter)
                  _buildStrokeWidthSelector(Drawingtool.highliter, scheme),
                IconButton(
                  tooltip: 'Eraser',
                  color: selectedTool == Drawingtool.eraser
                      ? scheme.primary
                      : null,
                  onPressed: () => _selectTool(Drawingtool.eraser),
                  icon: const _ToolIconGlyph(kind: _ToolIconKind.eraser),
                ),
                IconButton(
                  tooltip: 'Pan & Zoom',
                  color:
                      selectedTool == Drawingtool.pan ? scheme.primary : null,
                  onPressed: () => _selectTool(Drawingtool.pan),
                  icon: const Icon(Icons.pan_tool_alt_outlined),
                ),
                IconButton(
                  tooltip: 'Shape Assist',
                  color: _shapeAssist ? scheme.primary : null,
                  onPressed: () => setState(() => _shapeAssist = !_shapeAssist),
                  icon: const Icon(Icons.category_outlined),
                ),
                IconButton(
                  tooltip: 'Import image',
                  onPressed: _importImageToCanvas,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                ),
                IconButton(
                  tooltip: 'Clear canvas',
                  onPressed: (_strokes.isEmpty && _images.isEmpty)
                      ? null
                      : () async {
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Clear Canvas?'),
                              content: const Text(
                                'This removes all strokes and images (you can Undo afterwards).',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(ctx).pop(false),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.of(ctx).pop(true),
                                  child: const Text('Clear'),
                                ),
                              ],
                            ),
                          );
                          if (confirm == true && mounted) {
                            setState(() {
                              _pushUndoSnapshot(_strokes, _images);
                              _strokes.clear();
                              _images.clear();
                              _selectedImageId = null;
                              _hasUnsavedChanges = true;
                              _canvasRevision++;
                            });
                          }
                        },
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildImageTransformGesture({
    required CanvasImage fallbackImage,
    required void Function(CanvasImage current, Offset delta) onDelta,
    required Widget child,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) {
        _imageGestureStartSnapshot = List<CanvasImage>.from(_images);
      },
      onPanUpdate: (details) {
        onDelta(_selectedImage ?? fallbackImage, details.delta);
      },
      onPanEnd: (_) {
        if (_imageGestureStartSnapshot != null) {
          _pushUndoSnapshot(_strokes, _imageGestureStartSnapshot);
          _imageGestureStartSnapshot = null;
        }
      },
      onLongPressStart: (_) {
        HapticFeedback.selectionClick();
        _imageGestureStartSnapshot = List<CanvasImage>.from(_images);
        _lastLongPressOffset = Offset.zero;
      },
      onLongPressMoveUpdate: (details) {
        final stepDelta = details.offsetFromOrigin - _lastLongPressOffset;
        _lastLongPressOffset = details.offsetFromOrigin;
        onDelta(_selectedImage ?? fallbackImage, stepDelta);
      },
      onLongPressEnd: (_) {
        if (_imageGestureStartSnapshot != null) {
          _pushUndoSnapshot(_strokes, _imageGestureStartSnapshot);
          _imageGestureStartSnapshot = null;
          _lastLongPressOffset = Offset.zero;
        }
      },
      child: child,
    );
  }

  Widget _buildSelectedImageOverlay(CanvasImage img, double canvasWidth) {
    final palette = KittyPalette.of(context);
    const double overlayPad = 24.0;
    final boxWidth = math.max(img.size.width, 96.0) + overlayPad * 2;
    final boxHeight = img.size.height + overlayPad * 2;

    return Positioned(
      left: img.position.dx - overlayPad,
      top: img.position.dy - overlayPad,
      width: boxWidth,
      height: boxHeight,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(
          gestureSettings: const DeviceGestureSettings(touchSlop: 2.0),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: overlayPad,
              top: overlayPad,
              width: img.size.width,
              height: img.size.height,
              child: _buildImageTransformGesture(
                fallbackImage: img,
                onDelta: (current, delta) =>
                    _moveImageByDelta(current, delta, canvasWidth),
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: palette.primaryGinger, width: 2),
                    color: palette.primaryGinger.withValues(alpha: 0.06),
                  ),
                ),
              ),
            ),
            Positioned(
              top: overlayPad + 4,
              left: overlayPad + math.max(img.size.width, 96.0) - 74,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Material(
                    color: palette.cream.withValues(alpha: 0.96),
                    shape: const CircleBorder(),
                    elevation: 2,
                    child: PopupMenuButton<String>(
                      tooltip: 'Image options',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      icon: Icon(
                        Icons.more_vert,
                        size: 18,
                        color: palette.primaryText,
                      ),
                      onSelected: (action) {
                        if (action == 'to_back') {
                          _moveSelectedImageToBack();
                        } else if (action == 'to_front') {
                          _moveSelectedImageToFront();
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem<String>(
                          value: 'to_back',
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.flip_to_back, size: 18),
                              const SizedBox(width: 8),
                              const Text('Move to back'),
                              if (!img.inFront) ...[
                                const SizedBox(width: 6),
                                Icon(
                                  Icons.circle,
                                  size: 8,
                                  color: palette.primaryGinger,
                                ),
                              ],
                            ],
                          ),
                        ),
                        PopupMenuItem<String>(
                          value: 'to_front',
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.flip_to_front, size: 18),
                              const SizedBox(width: 8),
                              const Text('Move to front'),
                              if (img.inFront) ...[
                                const SizedBox(width: 6),
                                Icon(
                                  Icons.circle,
                                  size: 8,
                                  color: palette.primaryGinger,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Material(
                    color: palette.cream.withValues(alpha: 0.96),
                    shape: const CircleBorder(),
                    elevation: 2,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _deleteSelectedImage,
                      child: Tooltip(
                        message: 'Delete image',
                        child: Padding(
                          padding: const EdgeInsets.all(7),
                          child: Icon(
                            Icons.delete_outline,
                            size: 18,
                            color: palette.error,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: overlayPad + img.size.width - 24,
              top: overlayPad + img.size.height - 24,
              width: 48,
              height: 48,
              child: _buildImageTransformGesture(
                fallbackImage: img,
                onDelta: (current, delta) =>
                    _resizeImageByDelta(current, delta, canvasWidth),
                child: Center(
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: palette.primaryGinger,
                      shape: BoxShape.circle,
                      border: Border.all(color: palette.warmWhite, width: 2),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black26,
                          blurRadius: 3,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                    child: Icon(
                      Icons.open_in_full,
                      size: 15,
                      color: palette.warmWhite,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void showMoreDialog() {
    Color pickerColor = selectedColor;
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text("Select Color"),
              content: SingleChildScrollView(
                child: ColorPicker(
                  pickerColor: pickerColor,
                  onColorChanged: (color) {
                    setDialogState(() => pickerColor = color);
                  },
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    _selectColorAndRecord(pickerColor);
                    Navigator.of(dialogContext).pop();
                  },
                  child: const Text('Apply'),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _RecentColorsPopupEntry extends PopupMenuEntry<String> {
  final List<Color> colors;
  final Color selectedColor;
  final ValueChanged<Color> onColorSelected;

  const _RecentColorsPopupEntry({
    required this.colors,
    required this.selectedColor,
    required this.onColorSelected,
  });

  @override
  double get height => 116;

  @override
  bool represents(String? value) => false;

  @override
  State<_RecentColorsPopupEntry> createState() =>
      _RecentColorsPopupEntryState();
}

class _RecentColorsPopupEntryState extends State<_RecentColorsPopupEntry> {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Recent Colors',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: 156,
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final color in widget.colors)
                  InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () {
                      Navigator.of(context).pop();
                      widget.onColorSelected(color);
                    },
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: widget.selectedColor.toARGB32() ==
                                  color.toARGB32()
                              ? scheme.primary
                              : scheme.outlineVariant,
                          width: widget.selectedColor.toARGB32() ==
                                  color.toARGB32()
                              ? 2.5
                              : 1.2,
                        ),
                      ),
                      child: widget.selectedColor.toARGB32() ==
                              color.toARGB32()
                          ? Icon(
                              Icons.check,
                              size: 16,
                              color: color.computeLuminance() < 0.45
                                  ? Colors.white
                                  : Colors.black,
                            )
                          : null,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecognizedTextSheet extends StatefulWidget {
  final RecognitionResultData result;
  final String languageLabel;
  final String collection;
  final Future<void> Function(String text) onCopy;
  final void Function(int count) onAddTasks;
  final VoidCallback onRetry;
  final void Function(String text) onOpenInEditor;

  const _RecognizedTextSheet({
    required this.result,
    required this.languageLabel,
    required this.collection,
    required this.onCopy,
    required this.onAddTasks,
    required this.onRetry,
    required this.onOpenInEditor,
  });

  @override
  State<_RecognizedTextSheet> createState() => _RecognizedTextSheetState();
}

class _RecognizedTextSheetState extends State<_RecognizedTextSheet> {
  late final TextEditingController _textController;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(text: widget.result.text);
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        MediaQuery.of(context).viewInsets.bottom + 28,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const KittyAvatar(size: 34, mood: KittyMood.happy),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Recognized Text (${widget.languageLabel})',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                const Chip(
                  label: Text('Completed'),
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(Icons.check_circle_outline, size: 16),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _textController,
              maxLines: 6,
              minLines: 3,
              decoration: const InputDecoration(
                labelText: 'Edit recognized text',
                border: OutlineInputBorder(),
              ),
            ),
            if (widget.result.candidates.length > 1) ...[
              const SizedBox(height: 10),
              Text(
                'Alternatives',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: widget.result.candidates.map((cand) {
                  return ActionChip(
                    label: Text(cand),
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      setState(() {
                        _textController.text = cand;
                      });
                    },
                  );
                }).toList(),
              ),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    final currentText = _textController.text.trim();
                    if (currentText.isEmpty) return;
                    Navigator.of(context).pop();
                    await widget.onCopy(currentText);
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy'),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final currentText = _textController.text.trim();
                    if (currentText.isEmpty) return;
                    final linesList = currentText
                        .split('\n')
                        .map((l) => l.trim())
                        .where((l) => l.isNotEmpty)
                        .toList();
                    for (final line in linesList) {
                      await NoteMetadataStore.addTask(
                        StudyTask(
                          id: '${DateTime.now().microsecondsSinceEpoch}_${line.hashCode}',
                          title: line,
                          subject: widget.collection,
                          createdAt: DateTime.now(),
                        ),
                      );
                    }
                    if (context.mounted) Navigator.of(context).pop();
                    widget.onAddTasks(linesList.length);
                  },
                  icon: const Icon(Icons.checklist),
                  label: const Text('Add as Tasks'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    widget.onRetry();
                    Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
                FilledButton.icon(
                  onPressed: () {
                    final currentText = _textController.text.trim();
                    if (currentText.isEmpty) return;
                    Navigator.of(context).pop();
                    widget.onOpenInEditor(currentText);
                  },
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Open in Text Editor'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

enum _ToolIconKind { highlighter, eraser }

class _ToolIconGlyph extends StatelessWidget {
  final _ToolIconKind kind;

  const _ToolIconGlyph({required this.kind});

  @override
  Widget build(BuildContext context) {
    final color =
        IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurface;
    return SizedBox(
      width: 22,
      height: 22,
      child: CustomPaint(
        painter: _ToolIconPainter(kind: kind, color: color),
      ),
    );
  }
}

class _ToolIconPainter extends CustomPainter {
  final _ToolIconKind kind;
  final Color color;

  const _ToolIconPainter({required this.kind, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (kind == _ToolIconKind.highlighter) {
      // Tilted chisel-tip highlighter marker + highlight underline
      canvas.save();
      canvas.translate(w * 0.54, h * 0.44);
      canvas.rotate(-math.pi / 4);
      // Marker barrel
      final barrel = RRect.fromRectAndRadius(
        Rect.fromCenter(center: const Offset(2, 0), width: 11, height: 6.5),
        const Radius.circular(1.6),
      );
      canvas.drawRRect(barrel, stroke);
      // Chisel nib on left end
      final nib = Path()
        ..moveTo(-3.5, -2.4)
        ..lineTo(-7.2, -1.2)
        ..lineTo(-7.2, 2.2)
        ..lineTo(-3.5, 2.4)
        ..close();
      canvas.drawPath(nib, Paint()..color = color);
      canvas.restore();

      // Highlight stroke underneath
      canvas.drawLine(
        Offset(w * 0.18, h * 0.86),
        Offset(w * 0.82, h * 0.86),
        Paint()
          ..color = color.withValues(alpha: 0.75)
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round,
      );
    } else {
      // Tilted rectangular rubber eraser with sleeve divider + baseline
      canvas.save();
      canvas.translate(w * 0.48, h * 0.48);
      canvas.rotate(-math.pi / 4);
      final body = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: 13.5, height: 7.5),
        const Radius.circular(1.8),
      );
      canvas.drawRRect(body, stroke);
      // Split divider between rubber tip and sleeve
      canvas.drawLine(
        const Offset(-1.2, -3.7),
        const Offset(-1.2, 3.7),
        stroke,
      );
      // Shaded rubber end
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          const Rect.fromLTWH(0.0, -3.2, 6.2, 6.4),
          topRight: const Radius.circular(1.4),
          bottomRight: const Radius.circular(1.4),
        ),
        Paint()..color = color.withValues(alpha: 0.25),
      );
      canvas.restore();

      // Baseline under eraser
      canvas.drawLine(
        Offset(w * 0.44, h * 0.84),
        Offset(w * 0.86, h * 0.84),
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ToolIconPainter oldDelegate) {
    return oldDelegate.kind != kind || oldDelegate.color != color;
  }
}

void _paintPaperPattern(
  Canvas canvas,
  Rect rect, {
  required PaperTemplate template,
  required Color bgColor,
  required Color guideColor,
  required Color dotColor,
  required Color marginColor,
  required double spacing,
  required double lineStrokeWidth,
  required double dotStrokeWidth,
  required double marginX,
}) {
  canvas.drawRect(rect, Paint()..color = bgColor);
  if (template == PaperTemplate.blank) return;

  canvas.save();
  canvas.clipRect(rect);

  final guidePaint = Paint()
    ..color = guideColor
    ..strokeWidth = lineStrokeWidth;

  if (template == PaperTemplate.ruled) {
    for (double y = rect.top + spacing; y < rect.bottom; y += spacing) {
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), guidePaint);
    }
    final marginPaint = Paint()
      ..color = marginColor
      ..strokeWidth = lineStrokeWidth * 1.2;
    canvas.drawLine(
      Offset(rect.left + marginX, rect.top),
      Offset(rect.left + marginX, rect.bottom),
      marginPaint,
    );
  } else if (template == PaperTemplate.grid) {
    for (double y = rect.top + spacing; y < rect.bottom; y += spacing) {
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), guidePaint);
    }
    for (double x = rect.left + spacing; x < rect.right; x += spacing) {
      canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), guidePaint);
    }
  } else if (template == PaperTemplate.dotted) {
    final dotPaint = Paint()
      ..color = dotColor
      ..strokeWidth = dotStrokeWidth
      ..strokeCap = StrokeCap.round;

    final dots = <Offset>[];
    for (double y = rect.top + spacing; y < rect.bottom; y += spacing) {
      for (double x = rect.left + spacing; x < rect.right; x += spacing) {
        dots.add(Offset(x, y));
      }
    }
    canvas.drawPoints(ui.PointMode.points, dots, dotPaint);
  }

  canvas.restore();
}

class _TemplatePreviewPainter extends CustomPainter {
  final PaperTemplate template;
  final GridSize gridSize;
  final Color bgColor;
  final Color guideColor;
  final Color dotColor;
  final Color marginColor;

  const _TemplatePreviewPainter({
    required this.template,
    required this.gridSize,
    required this.bgColor,
    required this.guideColor,
    required this.dotColor,
    required this.marginColor,
  });

  double _previewSpacing(Size size) {
    if (template == PaperTemplate.grid) {
      switch (gridSize) {
        case GridSize.small:
          return size.width / 8.0;
        case GridSize.medium:
          return size.width / 5.2;
        case GridSize.large:
          return size.width / 3.2;
      }
    }
    if (template == PaperTemplate.dotted) {
      return size.width / 4.5;
    }
    return size.height / 4.5;
  }

  @override
  void paint(Canvas canvas, Size size) {
    _paintPaperPattern(
      canvas,
      Offset.zero & size,
      template: template,
      bgColor: bgColor,
      guideColor: guideColor,
      dotColor: dotColor,
      marginColor: marginColor,
      spacing: _previewSpacing(size),
      lineStrokeWidth: 0.9,
      dotStrokeWidth: 1.8,
      marginX: size.width * 0.24,
    );
  }

  @override
  bool shouldRepaint(covariant _TemplatePreviewPainter oldDelegate) {
    return oldDelegate.template != template ||
        oldDelegate.gridSize != gridSize ||
        oldDelegate.bgColor != bgColor ||
        oldDelegate.guideColor != guideColor ||
        oldDelegate.dotColor != dotColor ||
        oldDelegate.marginColor != marginColor;
  }
}

class Notecanvas extends CustomPainter {
  static final Expando<ui.Path> _strokePathCache = Expando<ui.Path>();

  final List<Stroke> strokes;
  final List<Offset> currentPoints;
  final Color selectedColor;
  final double strokewidth;
  final bool isHighlighter;
  final List<CanvasImage> images;
  final Map<String, ui.Image> decodedImages;
  final bool paintBackground;
  final PaperTemplate template;
  final GridSize gridSize;
  final bool isDarkPaper;
  final Color? paperBgColor;
  final Color? rulerColor;
  final int? revision;

  Notecanvas(
    this.strokes,
    this.currentPoints,
    this.selectedColor,
    this.strokewidth, {
    this.isHighlighter = false,
    this.images = const [],
    this.decodedImages = const {},
    this.paintBackground = true,
    this.template = PaperTemplate.blank,
    this.gridSize = GridSize.medium,
    this.isDarkPaper = false,
    this.paperBgColor,
    this.rulerColor,
    this.revision,
  });

  static ui.Path _buildSmoothPath(List<Offset> points) {
    final path = ui.Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 1; i < points.length - 1; i++) {
      final mid = Offset(
        (points[i].dx + points[i + 1].dx) / 2,
        (points[i].dy + points[i + 1].dy) / 2,
      );
      path.quadraticBezierTo(points[i].dx, points[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(points.last.dx, points.last.dy);
    return path;
  }

  void _paintImages(Canvas canvas, {required bool inFront}) {
    if (images.isEmpty || decodedImages.isEmpty) return;
    final imagePaint = Paint()..filterQuality = FilterQuality.medium;
    for (final img in images) {
      if (img.inFront != inFront) continue;
      final uiImg = decodedImages[img.filePath];
      if (uiImg == null) continue;
      final src = Rect.fromLTWH(
        0,
        0,
        uiImg.width.toDouble(),
        uiImg.height.toDouble(),
      );
      final dst = Rect.fromLTWH(
        img.position.dx,
        img.position.dy,
        img.size.width,
        img.size.height,
      );
      canvas.drawImageRect(uiImg, src, dst, imagePaint);
    }
  }

  void _paintTemplate(Canvas canvas, Size size) {
    final bgColor =
        paperBgColor ?? (isDarkPaper ? const Color(0xFF181C24) : Colors.white);
    final guideColor = rulerColor ??
        (isDarkPaper
            ? Colors.white.withValues(alpha: 0.14)
            : Colors.blueGrey.withValues(alpha: 0.20));
    final dotColor = rulerColor ??
        (isDarkPaper
            ? Colors.white.withValues(alpha: 0.26)
            : Colors.blueGrey.withValues(alpha: 0.36));
    final marginColor =
        Colors.redAccent.withValues(alpha: isDarkPaper ? 0.3 : 0.25);

    if (template == PaperTemplate.blank) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, size.height),
        Paint()..color = bgColor,
      );
      return;
    }

    final spacing = template == PaperTemplate.grid ? gridSize.spacing : 32.0;
    const pageHeight = 800.0;
    final pageCount = (size.height / pageHeight).ceil();

    for (int page = 0; page < pageCount; page++) {
      final pageTop = page * pageHeight;
      final pageBottom = math.min(pageTop + pageHeight, size.height);
      _paintPaperPattern(
        canvas,
        Rect.fromLTWH(0, pageTop, size.width, pageBottom - pageTop),
        template: template,
        bgColor: bgColor,
        guideColor: guideColor,
        dotColor: dotColor,
        marginColor: marginColor,
        spacing: spacing,
        lineStrokeWidth: 1.0,
        dotStrokeWidth: 2.2,
        marginX: 52.0,
      );
    }
  }

  void _paintStroke(
    Canvas canvas,
    List<Offset> points,
    Color color,
    double width,
    bool highlighter, {
    Stroke? cacheOwner,
  }) {
    if (points.isEmpty) return;

    Color effectiveColor = color;
    if (!highlighter) {
      if (isDarkPaper && color == Colors.black) {
        effectiveColor = Colors.white;
      } else if (!isDarkPaper && color == Colors.white) {
        effectiveColor = Colors.black;
      }
    }

    final effectiveWidth =
        highlighter ? (width * 3.5).clamp(14.0, 36.0) : width;

    final paint = Paint()
      ..color = highlighter
          ? effectiveColor.withValues(alpha: 0.38)
          : effectiveColor
      ..strokeWidth = effectiveWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    if (points.length == 1) {
      canvas.drawPoints(ui.PointMode.points, points, paint);
      return;
    }

    ui.Path? path;
    if (cacheOwner != null) {
      path = _strokePathCache[cacheOwner];
      if (path == null) {
        path = _buildSmoothPath(points);
        _strokePathCache[cacheOwner] = path;
      }
    } else {
      path = _buildSmoothPath(points);
    }
    canvas.drawPath(path, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (paintBackground) {
      _paintTemplate(canvas, size);
    }

    _paintImages(canvas, inFront: false);

    // Paint highlighter strokes underneath pen strokes for clean readability
    for (final stroke in strokes) {
      if (stroke.isHighlighter) {
        _paintStroke(
          canvas,
          stroke.points,
          stroke.color,
          stroke.strokeWidth,
          true,
          cacheOwner: stroke,
        );
      }
    }
    if (isHighlighter) {
      _paintStroke(
        canvas,
        currentPoints,
        selectedColor,
        strokewidth,
        true,
      );
    }

    for (final stroke in strokes) {
      if (!stroke.isHighlighter) {
        _paintStroke(
          canvas,
          stroke.points,
          stroke.color,
          stroke.strokeWidth,
          false,
          cacheOwner: stroke,
        );
      }
    }
    if (!isHighlighter) {
      _paintStroke(
        canvas,
        currentPoints,
        selectedColor,
        strokewidth,
        false,
      );
    }

    _paintImages(canvas, inFront: true);

    if (paintBackground) {
      final pageShadow = Paint()
        ..color = Colors.black.withValues(alpha: 0.25)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);

      final gapPaint = Paint()
        ..color = isDarkPaper
            ? const Color(0xFF0E1117)
            : const Color.fromARGB(255, 227, 227, 227);

      for (double y = 800.0; y < size.height; y += 800.0) {
        canvas.drawRect(Rect.fromLTWH(0, y, size.width, 8.0), pageShadow);
        canvas.drawRect(Rect.fromLTWH(0, y + 2.0, size.width, 20.0), gapPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant Notecanvas oldDelegate) {
    if (revision != null && oldDelegate.revision != null) {
      return revision != oldDelegate.revision;
    }
    return oldDelegate.strokes.length != strokes.length ||
        oldDelegate.currentPoints.length != currentPoints.length ||
        oldDelegate.selectedColor != selectedColor ||
        oldDelegate.strokewidth != strokewidth ||
        oldDelegate.isHighlighter != isHighlighter ||
        oldDelegate.images.length != images.length ||
        oldDelegate.decodedImages.length != decodedImages.length ||
        oldDelegate.paintBackground != paintBackground ||
        oldDelegate.template != template ||
        oldDelegate.gridSize != gridSize ||
        oldDelegate.isDarkPaper != isDarkPaper ||
        oldDelegate.paperBgColor != paperBgColor ||
        oldDelegate.rulerColor != rulerColor;
  }
}

class _CanvasScrollbar extends StatefulWidget {
  final TransformationController transformController;
  final double contentHeight;
  final double viewportHeight;

  const _CanvasScrollbar({
    required this.transformController,
    required this.contentHeight,
    required this.viewportHeight,
  });

  @override
  State<_CanvasScrollbar> createState() => _CanvasScrollbarState();
}

class _CanvasScrollbarState extends State<_CanvasScrollbar> {
  bool _isDragging = false;

  void _setScrollOffset(double nextOffset, double maxScroll) {
    final clamped = nextOffset.clamp(0.0, maxScroll);
    final nextMatrix = widget.transformController.value.clone();
    nextMatrix.setEntry(1, 3, -clamped);
    widget.transformController.value = nextMatrix;
  }

  @override
  Widget build(BuildContext context) {
    final palette = KittyPalette.of(context);
    final trackHeight = math.max(40.0, widget.viewportHeight - 16.0);

    return ValueListenableBuilder<Matrix4>(
      valueListenable: widget.transformController,
      builder: (context, matrix, _) {
        final scale = matrix.getMaxScaleOnAxis().clamp(0.5, 3.5);
        final scaledHeight = widget.contentHeight * scale;
        final maxScroll = math.max(0.0, scaledHeight - widget.viewportHeight);
        if (maxScroll <= 1.0) {
          return const SizedBox.shrink();
        }

        final currentOffset = (-matrix.getTranslation().y).clamp(0.0, maxScroll);
        final thumbHeight =
            ((widget.viewportHeight / scaledHeight) * trackHeight)
                .clamp(36.0, trackHeight);
        final availableTrack = math.max(1.0, trackHeight - thumbHeight);
        final thumbTop = (currentOffset / maxScroll) * availableTrack;

        return MediaQuery(
          data: MediaQuery.of(context).copyWith(
            gestureSettings: const DeviceGestureSettings(touchSlop: 2.0),
          ),
          child: Semantics(
            label: 'Canvas scrollbar',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) {
                final targetTop =
                    (details.localPosition.dy - thumbHeight / 2)
                        .clamp(0.0, availableTrack);
                _setScrollOffset(
                  (targetTop / availableTrack) * maxScroll,
                  maxScroll,
                );
              },
              onVerticalDragStart: (_) {
                setState(() => _isDragging = true);
              },
              onVerticalDragUpdate: (details) {
                final deltaScroll =
                    (details.delta.dy / availableTrack) * maxScroll;
                final cur =
                    (-widget.transformController.value.getTranslation().y)
                        .clamp(0.0, maxScroll);
                _setScrollOffset(cur + deltaScroll, maxScroll);
              },
              onVerticalDragEnd: (_) {
                setState(() => _isDragging = false);
              },
              onVerticalDragCancel: () {
                setState(() => _isDragging = false);
              },
              child: SizedBox(
                width: 16,
                height: trackHeight,
                child: Stack(
                  children: [
                    Positioned(
                      right: 3,
                      top: 0,
                      bottom: 0,
                      width: 6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette.borderColor.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 3,
                      top: thumbTop,
                      width: 6,
                      height: thumbHeight,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: _isDragging
                              ? palette.deepGinger
                              : palette.primaryGinger.withValues(alpha: 0.78),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
