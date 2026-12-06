import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:notepnp/models/note.dart';
import 'package:notepnp/models/textnote.dart';
import 'package:path_provider/path_provider.dart';

enum PaperTemplate {
  blank('Blank', 'blank'),
  ruled('Ruled', 'ruled'),
  grid('Grid', 'grid'),
  dotted('Dotted', 'dotted');

  final String label;
  final String storageKey;
  const PaperTemplate(this.label, this.storageKey);

  static PaperTemplate fromKey(String? key) {
    return PaperTemplate.values.firstWhere(
      (t) => t.storageKey == key,
      orElse: () => PaperTemplate.blank,
    );
  }
}

enum GridSize {
  small('Small', 'small', 20.0),
  medium('Medium', 'medium', 32.0),
  large('Large', 'large', 48.0);

  final String label;
  final String storageKey;
  final double spacing;
  const GridSize(this.label, this.storageKey, this.spacing);

  static GridSize fromKey(String? key) {
    return GridSize.values.firstWhere(
      (s) => s.storageKey == key,
      orElse: () => GridSize.medium,
    );
  }
}

class StudyTask {
  final String id;
  String title;
  String subject;
  bool isDone;
  DateTime? dueDate;
  final DateTime createdAt;

  StudyTask({
    required this.id,
    required this.title,
    this.subject = 'General',
    this.isDone = false,
    this.dueDate,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'subject': subject,
        'isDone': isDone,
        'dueDate': dueDate?.toIso8601String(),
        'createdAt': createdAt.toIso8601String(),
      };

  factory StudyTask.fromMap(Map<dynamic, dynamic> map) {
    return StudyTask(
      id: map['id']?.toString() ??
          DateTime.now().millisecondsSinceEpoch.toString(),
      title: map['title']?.toString() ?? '',
      subject: map['subject']?.toString() ?? 'General',
      isDone: map['isDone'] == true,
      dueDate: map['dueDate'] != null
          ? DateTime.tryParse(map['dueDate'].toString())
          : null,
      createdAt: map['createdAt'] != null
          ? (DateTime.tryParse(map['createdAt'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }
}

class NoteMetadataStore {
  static const String boxName = 'metadata_box';
  static const String darkModeKey = 'dark_mode';
  static const String _pinCodeKey = 'app_pin_code';
  static const String _tasksKey = 'study_tasks';
  static const String _pinnedPrefix = 'pinned_';
  static const String _tagsPrefix = 'tags_';
  static const String _templatePrefix = 'template_';
  static const String _gridSizePrefix = 'grid_size_';
  static const String _darkPaperPrefix = 'dark_paper_';
  static const String _paperBgColorPrefix = 'paper_bg_';
  static const String _rulerColorPrefix = 'ruler_color_';
  static const String _recentColorsKey = 'recent_drawing_colors';

  static const int maxRecentColors = 8;
  static const List<Color> defaultRecentColors = [
    Color(0xFF000000),
    Color(0xFFE53935),
    Color(0xFF1E88E5),
    Color(0xFF43A047),
    Color(0xFFFB8C00),
    Color(0xFF8E24AA),
    Color(0xFFFDD835),
    Color(0xFF00ACC1),
  ];

  static Box<dynamic> get _box => Hive.box<dynamic>(boxName);

  static ValueListenable<Box<dynamic>> listenable({List<Object>? keys}) =>
      _box.listenable(keys: keys);

  static bool isDarkMode() => _box.get(darkModeKey, defaultValue: false) == true;

  static Future<void> setDarkMode(bool value) async {
    await _box.put(darkModeKey, value);
  }

  static String? getPinCode() {
    final pin = _box.get(_pinCodeKey) as String?;
    return (pin != null && pin.isNotEmpty) ? pin : null;
  }

  static Future<void> setPinCode(String? pin) async {
    if (pin == null || pin.isEmpty) {
      await _box.delete(_pinCodeKey);
    } else {
      await _box.put(_pinCodeKey, pin);
    }
  }

  static bool isPinned(String fileName) {
    return _box.get('$_pinnedPrefix$fileName', defaultValue: false) == true;
  }

  static Future<void> togglePin(String fileName) async {
    await _box.put('$_pinnedPrefix$fileName', !isPinned(fileName));
  }

  static List<String> getTags(String fileName) {
    final raw = _box.get('$_tagsPrefix$fileName');
    if (raw is List) {
      return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    }
    return [];
  }

  static Future<void> setTags(String fileName, List<String> tags) async {
    final cleaned = tags
        .map((t) => t.trim().replaceAll('#', ''))
        .where((t) => t.isNotEmpty)
        .toSet()
        .toList();
    await _box.put('$_tagsPrefix$fileName', cleaned);
  }

  static List<String> getAllUsedTags() {
    final tags = <String>{};
    for (final key in _box.keys) {
      if (key is String && key.startsWith(_tagsPrefix)) {
        final raw = _box.get(key);
        if (raw is List) {
          for (final item in raw) {
            final t = item.toString().trim();
            if (t.isNotEmpty) tags.add(t);
          }
        }
      }
    }
    final sorted = tags.toList()..sort();
    return sorted;
  }

  static PaperTemplate getPaperTemplate(String? fileName) {
    if (fileName == null) return PaperTemplate.blank;
    final key = _box.get('$_templatePrefix$fileName') as String?;
    return PaperTemplate.fromKey(key);
  }

  static Future<void> setPaperTemplate(
    String fileName,
    PaperTemplate template,
  ) async {
    await _box.put('$_templatePrefix$fileName', template.storageKey);
  }

  static GridSize getGridSize(String? fileName) {
    if (fileName == null) return GridSize.medium;
    final key = _box.get('$_gridSizePrefix$fileName') as String?;
    return GridSize.fromKey(key);
  }

  static Future<void> setGridSize(String fileName, GridSize size) async {
    await _box.put('$_gridSizePrefix$fileName', size.storageKey);
  }

  static bool isDarkPaper(String? fileName) {
    if (fileName == null) return isDarkMode();
    return _box.get('$_darkPaperPrefix$fileName', defaultValue: isDarkMode()) ==
        true;
  }

  static Future<void> setDarkPaper(String fileName, bool value) async {
    await _box.put('$_darkPaperPrefix$fileName', value);
  }

  static Color? _getColor(String key) {
    final raw = _box.get(key);
    return raw is int ? Color(raw) : null;
  }

  static Future<void> _setColor(String key, Color? color) async {
    if (color == null) {
      await _box.delete(key);
    } else {
      await _box.put(key, color.toARGB32());
    }
  }

  static Color? getPaperBgColor(String? fileName) {
    if (fileName == null) return null;
    return _getColor('$_paperBgColorPrefix$fileName');
  }

  static Future<void> setPaperBgColor(String fileName, Color? color) async {
    await _setColor('$_paperBgColorPrefix$fileName', color);
  }

  static Color? getRulerColor(String? fileName) {
    if (fileName == null) return null;
    return _getColor('$_rulerColorPrefix$fileName');
  }

  static Future<void> setRulerColor(String fileName, Color? color) async {
    await _setColor('$_rulerColorPrefix$fileName', color);
  }

  static List<Color> getRecentDrawingColors() {
    final raw = _box.get(_recentColorsKey);
    if (raw is List && raw.isNotEmpty) {
      final parsed = raw
          .whereType<int>()
          .map((argb) => Color(argb))
          .take(maxRecentColors)
          .toList();
      if (parsed.isNotEmpty) {
        return parsed;
      }
    }
    return List<Color>.from(defaultRecentColors);
  }

  static Future<void> recordRecentDrawingColor(Color color) async {
    final current = getRecentDrawingColors();
    final targetArgb = color.toARGB32();
    final updated = <Color>[
      color,
      ...current.where((c) => c.toARGB32() != targetArgb),
    ].take(maxRecentColors).toList();
    await _box.put(
      _recentColorsKey,
      updated.map((c) => c.toARGB32()).toList(),
    );
  }

  static Future<void> deleteMetadata(String fileName) async {
    await _box.deleteAll([
      '$_pinnedPrefix$fileName',
      '$_tagsPrefix$fileName',
      '$_templatePrefix$fileName',
      '$_gridSizePrefix$fileName',
      '$_darkPaperPrefix$fileName',
      '$_paperBgColorPrefix$fileName',
      '$_rulerColorPrefix$fileName',
    ]);
  }

  static List<StudyTask> getTasks() {
    final raw = _box.get(_tasksKey);
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((m) => StudyTask.fromMap(m))
          .toList()
        ..sort((a, b) {
          if (a.isDone != b.isDone) return a.isDone ? 1 : -1;
          if (a.dueDate != null && b.dueDate != null) {
            return a.dueDate!.compareTo(b.dueDate!);
          }
          if (a.dueDate != null) return -1;
          if (b.dueDate != null) return 1;
          return b.createdAt.compareTo(a.createdAt);
        });
    }
    return [];
  }

  static Future<void> saveTasks(List<StudyTask> tasks) async {
    await _box.put(_tasksKey, tasks.map((t) => t.toMap()).toList());
  }

  static Future<void> addTask(StudyTask task) async {
    final tasks = getTasks();
    tasks.insert(0, task);
    await saveTasks(tasks);
  }

  static Future<void> toggleTask(String id) async {
    final tasks = getTasks();
    for (final t in tasks) {
      if (t.id == id) {
        t.isDone = !t.isDone;
        break;
      }
    }
    await saveTasks(tasks);
  }

  static Future<void> deleteTask(String id) async {
    final tasks = getTasks()..removeWhere((t) => t.id == id);
    await saveTasks(tasks);
  }

  static Future<void> clearCompletedTasks() async {
    final tasks = getTasks()..removeWhere((t) => t.isDone);
    await saveTasks(tasks);
  }

  static String extractPlainTextFromDeltaJson(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is List) {
        final buffer = StringBuffer();
        for (final op in decoded) {
          if (op is Map && op['insert'] is String) {
            buffer.write(op['insert']);
          }
        }
        return buffer.toString();
      }
    } catch (_) {}
    return '';
  }

  static Future<String> readTextNotePlainText(String fileName) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/$fileName');
      if (!await file.exists()) return '';
      final content = await file.readAsString();
      return extractPlainTextFromDeltaJson(content);
    } catch (_) {
      return '';
    }
  }

  static Future<void> _deleteNoteFileAndMetadata(String fileName) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/$fileName');
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
    await deleteMetadata(fileName);
  }

  static Future<void> deleteDrawingNote(DrawingNote note) async {
    await _deleteNoteFileAndMetadata(note.fileName);
    await note.delete();
  }

  static Future<void> deleteTextNote(TextNote note) async {
    await _deleteNoteFileAndMetadata(note.fileName);
    await note.delete();
  }
}
