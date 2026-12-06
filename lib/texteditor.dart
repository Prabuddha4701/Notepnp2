import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill/quill_delta.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:notepnp/models/textnote.dart';
import 'package:notepnp/services/media_service.dart';
import 'package:notepnp/services/note_metadata_store.dart';
import 'package:notepnp/theme/kitty_theme.dart';
import 'package:notepnp/widgets/note_actions.dart';
import 'package:path_provider/path_provider.dart';

enum _TextToolbarGroup {
  history('History', Icons.history),
  text('Text', Icons.text_format),
  color('Color', Icons.palette_outlined),
  listsAlign('Lists & Align', Icons.format_list_bulleted),
  tools('Tools', Icons.handyman_outlined);

  final String label;
  final IconData icon;
  const _TextToolbarGroup(this.label, this.icon);
}

class TextEditorContainer extends StatefulWidget {
  final TextNote? note;
  final String? fileName;
  final String? initialText;
  final String? initialCollection;

  const TextEditorContainer({
    super.key,
    this.note,
    this.fileName,
    this.initialText,
    this.initialCollection,
  });

  @override
  State<TextEditorContainer> createState() => _TextEditor();
}

class _TextEditor extends State<TextEditorContainer> {
  late QuillController _controller;
  final FocusNode _editorFocusNode = FocusNode();
  final ScrollController _editorScrollController = ScrollController();
  StreamSubscription<DocChange>? _docChangeSub;

  bool _hasUnsavedChanges = false;
  bool _isExiting = false;
  int _wordCount = 0;
  int _charCount = 0;
  _TextToolbarGroup? _expandedToolbarGroup;

  @override
  void initState() {
    super.initState();
    if (widget.initialText != null && widget.initialText!.isNotEmpty) {
      String textToInsert = widget.initialText!;
      if (!textToInsert.endsWith('\n')) {
        textToInsert += '\n';
      }
      final delta = Delta()..insert(textToInsert);
      _controller = QuillController(
        document: Document.fromDelta(delta),
        selection: const TextSelection.collapsed(offset: 0),
      );
      _hasUnsavedChanges = true;
      _attachDocListener();
      _updateCounts();
    } else {
      _controller = QuillController.basic();
      _attachDocListener();
      if (widget.fileName != null || widget.note != null) {
        _loadNote();
      }
    }
  }

  void _attachDocListener() {
    _docChangeSub?.cancel();
    _docChangeSub = _controller.document.changes.listen((_) {
      if (!mounted) return;
      _updateCounts();
      if (!_hasUnsavedChanges) {
        setState(() {
          _hasUnsavedChanges = true;
        });
      }
    });
  }

  static final RegExp _whitespaceRegex = RegExp(r'\s+');

  String _getPlainText() => _controller.document.toPlainText();

  void _updateCounts() {
    final plain = _getPlainText().trim();
    final chars = plain.replaceAll('\n', '').length;
    final words = plain.isEmpty
        ? 0
        : plain.split(_whitespaceRegex).where((w) => w.isNotEmpty).length;
    if (mounted && (chars != _charCount || words != _wordCount)) {
      setState(() {
        _charCount = chars;
        _wordCount = words;
      });
    }
  }

  @override
  void dispose() {
    _docChangeSub?.cancel();
    _controller.dispose();
    _editorFocusNode.dispose();
    _editorScrollController.dispose();
    super.dispose();
  }

  TextNote? _findExistingNote(Box<TextNote> box, String? targetFileName) {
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

  Future<bool> _saveNote(
    String title,
    String collection, {
    List<String>? tags,
  }) async {
    final box = Hive.box<TextNote>('text_note_box');
    final existingNote = _findExistingNote(
      box,
      widget.fileName ?? widget.note?.fileName,
    );
    final fileName = existingNote?.fileName ??
        widget.fileName ??
        "note_${DateTime.now().millisecondsSinceEpoch}";

    try {
      final jsonContent = jsonEncode(_controller.document.toDelta().toJson());
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/$fileName');
      await file.writeAsString(jsonContent);

      if (tags != null) {
        await NoteMetadataStore.setTags(fileName, tags);
      }

      if (existingNote != null) {
        existingNote
          ..collection = collection
          ..title = title
          ..date = DateTime.now();
        await existingNote.save();
      } else {
        final newTextNote = TextNote(
          collection: collection,
          title: title,
          fileName: fileName,
          date: DateTime.now(),
        );
        await box.add(newTextNote);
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

  Future<bool> showDialogBox() async {
    final box = Hive.box<TextNote>('text_note_box');
    final existingNote = _findExistingNote(
      box,
      widget.fileName ?? widget.note?.fileName,
    );
    final titleController = TextEditingController(
      text: existingNote?.title ?? '',
    );
    final collectionController = TextEditingController(
      text: existingNote?.collection ?? widget.initialCollection ?? '',
    );
    final tagsController = TextEditingController(
      text: existingNote != null
          ? NoteMetadataStore.getTags(existingNote.fileName).join(', ')
          : '',
    );

    bool didSave = false;
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: Text(existingNote != null ? "Update Note" : "Save Note"),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    labelText: "Title",
                    hintText: "e.g. Biology Ch. 2",
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: collectionController,
                  decoration: const InputDecoration(
                    labelText: "Notebook / Subject",
                    hintText: "e.g. Biology",
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: tagsController,
                  decoration: const InputDecoration(
                    labelText: "Tags (optional)",
                    hintText: "e.g. lecture, exam",
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text("Cancel"),
              ),
              FilledButton(
                onPressed: () async {
                  final title = titleController.text.trim();
                  final rawCollection = collectionController.text.trim();
                  final collection =
                      rawCollection.isEmpty ? 'General' : rawCollection;
                  if (title.isEmpty) return;

                  final parsedTags = tagsController.text
                      .split(',')
                      .map((t) => t.trim())
                      .where((t) => t.isNotEmpty)
                      .toList();

                  final saved = await _saveNote(
                    title,
                    collection,
                    tags: parsedTags,
                  );
                  if (saved) {
                    didSave = true;
                    if (dialogContext.mounted) {
                      Navigator.of(dialogContext).pop();
                    }
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Note saved')),
                      );
                    }
                  }
                },
                child: const Text("Save"),
              ),
            ],
          );
        },
      );
    } finally {
      titleController.dispose();
      collectionController.dispose();
      tagsController.dispose();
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
      final jsonResponse = jsonDecode(content);
      final newController = QuillController(
        document: Document.fromJson(jsonResponse),
        selection: const TextSelection.collapsed(offset: 0),
      );

      if (!mounted) {
        newController.dispose();
        return;
      }

      final oldController = _controller;
      setState(() {
        _controller = newController;
        _hasUnsavedChanges = false;
      });
      _attachDocListener();
      _updateCounts();
      oldController.dispose();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load note: $e')),
        );
      }
    }
  }

  Future<void> _importImage() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final pickedPath = await MediaService.pickImage();
      if (pickedPath == null || !mounted) return;

      final docLength = _controller.document.length;
      final sel = _controller.selection;
      final start = sel.isValid
          ? sel.start.clamp(0, docLength > 0 ? docLength - 1 : 0)
          : (docLength > 0 ? docLength - 1 : 0);
      final end = sel.isValid
          ? sel.end.clamp(start, docLength > 0 ? docLength - 1 : 0)
          : start;

      _controller.replaceText(
        start,
        end - start,
        BlockEmbed.image(pickedPath),
        null,
      );
      final maxOffset =
          _controller.document.length > 0 ? _controller.document.length - 1 : 0;
      _controller.updateSelection(
        TextSelection.collapsed(offset: (start + 1).clamp(0, maxOffset)),
        ChangeSource.local,
      );
      if (mounted) {
        setState(() {
          _hasUnsavedChanges = true;
        });
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('Image import failed: $e')),
        );
      }
    }
  }

  Future<void> _handleBackNavigation() async {
    if (_isExiting) return;

    final hasContent = _controller.document.length > 1;
    if (!_hasUnsavedChanges || (!hasContent && widget.note == null)) {
      _isExiting = true;
      if (mounted) Navigator.of(context).pop();
      return;
    }

    final box = Hive.box<TextNote>('text_note_box');
    final existingNote = _findExistingNote(
      box,
      widget.fileName ?? widget.note?.fileName,
    );

    if (existingNote != null) {
      _isExiting = true;
      await _saveNote(existingNote.title, existingNote.collection);
      if (mounted) Navigator.of(context).pop();
      return;
    }

    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save changes?'),
        content: const Text('You have unsaved text in this note.'),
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
      final saved = await showDialogBox();
      if (saved && mounted) {
        _isExiting = true;
        Navigator.of(context).pop();
      }
    }
  }

  Future<void> _convertLinesToTasks() async {
    final plain = _getPlainText().trim();
    if (plain.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Write some lines first')),
      );
      return;
    }
    final lines = plain
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    final subject =
        widget.note?.collection ?? widget.initialCollection ?? 'General';

    for (final line in lines) {
      await NoteMetadataStore.addTask(
        StudyTask(
          id: '${DateTime.now().microsecondsSinceEpoch}_${line.hashCode}',
          title: line,
          subject: subject,
          createdAt: DateTime.now(),
        ),
      );
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Added ${lines.length} task(s) to Study Tasks')),
      );
    }
  }

  List<Widget> _buildButtonsForGroup(_TextToolbarGroup group) {
    switch (group) {
      case _TextToolbarGroup.history:
        return [
          QuillToolbarHistoryButton(
            isUndo: true,
            controller: _controller,
          ),
          QuillToolbarHistoryButton(
            isUndo: false,
            controller: _controller,
          ),
        ];
      case _TextToolbarGroup.text:
        return [
          QuillToolbarSelectHeaderStyleDropdownButton(
            controller: _controller,
          ),
          QuillToolbarFontSizeButton(
            controller: _controller,
          ),
          QuillToolbarFontFamilyButton(
            controller: _controller,
            options: const QuillToolbarFontFamilyButtonOptions(
              items: {
                'Sans Serif': 'sans-serif',
                'Serif': 'serif',
                'Monospace': 'monospace',
                'Condensed': 'sans-serif-condensed',
                'Light': 'sans-serif-light',
                'Medium': 'sans-serif-medium',
                'Cursive': 'cursive',
                'Casual': 'casual',
                'Clear': 'Clear',
              },
            ),
          ),
          QuillToolbarToggleStyleButton(
            attribute: Attribute.bold,
            controller: _controller,
          ),
          QuillToolbarToggleStyleButton(
            attribute: Attribute.italic,
            controller: _controller,
          ),
          QuillToolbarToggleStyleButton(
            attribute: Attribute.underline,
            controller: _controller,
          ),
          QuillToolbarToggleStyleButton(
            attribute: Attribute.strikeThrough,
            controller: _controller,
          ),
          QuillToolbarToggleStyleButton(
            attribute: Attribute.inlineCode,
            controller: _controller,
          ),
        ];
      case _TextToolbarGroup.color:
        return [
          QuillToolbarColorButton(
            controller: _controller,
            isBackground: false,
          ),
          QuillToolbarColorButton(
            controller: _controller,
            isBackground: true,
          ),
          QuillToolbarClearFormatButton(
            controller: _controller,
          ),
        ];
      case _TextToolbarGroup.listsAlign:
        return [
          QuillToolbarToggleStyleButton(
            attribute: Attribute.ul,
            controller: _controller,
          ),
          QuillToolbarToggleStyleButton(
            attribute: Attribute.ol,
            controller: _controller,
          ),
          QuillToolbarToggleCheckListButton(
            controller: _controller,
          ),
          QuillToolbarIndentButton(
            controller: _controller,
            isIncrease: false,
          ),
          QuillToolbarIndentButton(
            controller: _controller,
            isIncrease: true,
          ),
          QuillToolbarToggleStyleButton(
            attribute: Attribute.leftAlignment,
            controller: _controller,
          ),
          QuillToolbarToggleStyleButton(
            attribute: Attribute.centerAlignment,
            controller: _controller,
          ),
          QuillToolbarToggleStyleButton(
            attribute: Attribute.rightAlignment,
            controller: _controller,
          ),
          QuillToolbarToggleStyleButton(
            attribute: Attribute.justifyAlignment,
            controller: _controller,
          ),
          QuillToolbarToggleStyleButton(
            attribute: Attribute.blockQuote,
            controller: _controller,
          ),
          QuillToolbarToggleStyleButton(
            attribute: Attribute.codeBlock,
            controller: _controller,
          ),
        ];
      case _TextToolbarGroup.tools:
        return [
          IconButton(
            tooltip: 'Import image',
            onPressed: _importImage,
            icon: const Icon(Icons.add_photo_alternate_outlined),
          ),
          QuillToolbarLinkStyleButton(
            controller: _controller,
          ),
          QuillToolbarSearchButton(
            controller: _controller,
          ),
        ];
    }
  }

  Widget _buildGroupedTopToolbar(KittyPalette palette) {
    final activeGroup = _expandedToolbarGroup;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: palette.cream,
        border: Border(
          bottom: BorderSide(color: palette.borderColor),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: _TextToolbarGroup.values.map((group) {
                final isSelected = activeGroup == group;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      setState(() {
                        _expandedToolbarGroup = isSelected ? null : group;
                      });
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color:
                            isSelected ? palette.softGinger : palette.warmWhite,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isSelected
                              ? palette.primaryGinger
                              : palette.borderColor,
                          width: isSelected ? 1.4 : 1.0,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            group.icon,
                            size: 16,
                            color: isSelected
                                ? palette.deepGinger
                                : palette.primaryText,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            group.label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: isSelected
                                  ? palette.darkBrown
                                  : palette.primaryText,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            isSelected ? Icons.expand_less : Icons.expand_more,
                            size: 16,
                            color: isSelected
                                ? palette.deepGinger
                                : palette.secondaryText,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeInOut,
            child: activeGroup == null
                ? const SizedBox.shrink()
                : Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: palette.warmWhite,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: palette.borderColor),
                      ),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: _buildButtonsForGroup(activeGroup),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fileName = widget.fileName ?? widget.note?.fileName;
    final palette = KittyPalette.of(context);

    return PopScope(
      canPop: !_hasUnsavedChanges || _isExiting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleBackNavigation();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.note?.title ?? "Text Editor"),
          actions: [
            IconButton(
              tooltip: 'Save note',
              onPressed: showDialogBox,
              icon: const Icon(Icons.save_outlined),
            ),
            PopupMenuButton<String>(
              onSelected: (value) async {
                if (value == 'copy') {
                  final text = _getPlainText().trim();
                  await Clipboard.setData(ClipboardData(text: text));
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Copied plain text')),
                    );
                  }
                } else if (value == 'tasks') {
                  await _convertLinesToTasks();
                } else if (value == 'tags' && fileName != null) {
                  await showEditTagsDialog(context, fileName);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'copy',
                  child: Text('Copy plain text'),
                ),
                const PopupMenuItem(
                  value: 'tasks',
                  child: Text('Convert lines to Study Tasks'),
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
        body: Column(
          children: [
            _buildGroupedTopToolbar(palette),
            Expanded(
              child: Scrollbar(
                controller: _editorScrollController,
                thumbVisibility: true,
                interactive: true,
                child: Padding(
                  padding: const EdgeInsets.all(14.0),
                  child: QuillEditor.basic(
                    controller: _controller,
                    focusNode: _editorFocusNode,
                    scrollController: _editorScrollController,
                    config: const QuillEditorConfig(
                      embedBuilders: [_LocalImageEmbedBuilder()],
                    ),
                  ),
                ),
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: palette.cream,
                border: Border(
                  top: BorderSide(color: palette.borderColor),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '$_wordCount words • $_charCount chars',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  Text(
                    _hasUnsavedChanges ? 'Unsaved changes' : 'Saved locally',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: _hasUnsavedChanges
                              ? palette.deepGinger
                              : palette.secondaryText,
                          fontWeight: _hasUnsavedChanges
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LocalImageEmbedBuilder extends EmbedBuilder {
  const _LocalImageEmbedBuilder();

  @override
  String get key => BlockEmbed.imageType;

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final path = embedContext.node.value.data?.toString() ?? '';
    final file = File(path);
    final palette = KittyPalette.of(context);
    final exists = path.isNotEmpty && file.existsSync();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Stack(
        children: [
          GestureDetector(
            onTap: exists
                ? () {
                    showDialog<void>(
                      context: context,
                      builder: (ctx) => Dialog(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 460),
                              child: InteractiveViewer(
                                child: Image.file(file, fit: BoxFit.contain),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(8.0),
                              child: TextButton(
                                onPressed: () => Navigator.of(ctx).pop(),
                                child: const Text('Close'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                : null,
            child: Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxHeight: 340),
              decoration: BoxDecoration(
                color: palette.secondaryBackground,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: palette.borderColor),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: exists
                    ? Image.file(file, fit: BoxFit.contain)
                    : Padding(
                        padding: const EdgeInsets.all(20),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.broken_image_outlined,
                              color: palette.secondaryText,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Image not found',
                              style: TextStyle(color: palette.secondaryText),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
          ),
          if (!embedContext.readOnly)
            Positioned(
              top: 6,
              right: 6,
              child: Material(
                color: palette.cream.withValues(alpha: 0.92),
                shape: const CircleBorder(),
                elevation: 2,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () {
                    final offset = embedContext.node.documentOffset;
                    final docLen = embedContext.controller.document.length;
                    if (offset >= 0 && offset < docLen) {
                      embedContext.controller.replaceText(offset, 1, '', null);
                      final maxOffset =
                          embedContext.controller.document.length > 0
                              ? embedContext.controller.document.length - 1
                              : 0;
                      embedContext.controller.updateSelection(
                        TextSelection.collapsed(
                          offset: offset.clamp(0, maxOffset),
                        ),
                        ChangeSource.local,
                      );
                    }
                  },
                  child: Tooltip(
                    message: 'Remove image',
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        Icons.close,
                        size: 16,
                        color: palette.error,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
