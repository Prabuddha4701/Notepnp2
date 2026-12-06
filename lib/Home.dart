import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:notepnp/Drawingscreen.dart';
import 'package:notepnp/listview.dart';
import 'package:notepnp/listview2.dart';
import 'package:notepnp/models/note.dart';
import 'package:notepnp/models/textnote.dart';
import 'package:notepnp/services/note_metadata_store.dart';
import 'package:notepnp/texteditor.dart';
import 'package:notepnp/theme/kitty_theme.dart';
import 'package:notepnp/widgets/kitty_widgets.dart';
import 'package:notepnp/widgets/note_actions.dart';

enum Tabs { handwriting, text, tasks }

enum SmartFilter { all, recent }

class Homescreen extends StatefulWidget {
  const Homescreen({super.key});

  @override
  State<Homescreen> createState() => _HomescreenState();
}

class _HomescreenState extends State<Homescreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();

  Tabs _currentTab = Tabs.handwriting;
  SmartFilter _smartFilter = SmartFilter.all;
  String? _selectedTag;
  String _searchQuery = '';

  bool _isCollectionSelectionMode = false;
  final Set<String> _selectedCollections = <String>{};
  bool _isDeletingCollections = false;

  final Map<String, String> _textContentCache = {};
  bool _isWarmingTextCache = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: Tabs.values.length, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging &&
          _currentTab != Tabs.values[_tabController.index]) {
        setState(() {
          _currentTab = Tabs.values[_tabController.index];
          _isCollectionSelectionMode = false;
          _selectedCollections.clear();
        });
      }
    });
    _warmTextSearchCache();
  }

  List<String> _visibleCollectionsForCurrentTab() {
    if (_hasActiveNoteFilter) return const [];
    if (_currentTab == Tabs.handwriting) {
      return Hive.box<DrawingNote>('drawing_notes_box')
          .values
          .map((n) => n.collection)
          .toSet()
          .toList()
        ..sort();
    }
    if (_currentTab == Tabs.text) {
      return Hive.box<TextNote>('text_note_box')
          .values
          .map((n) => n.collection)
          .toSet()
          .toList()
        ..sort();
    }
    return const [];
  }

  void _enterCollectionSelectionMode(String collection) {
    setState(() {
      _isCollectionSelectionMode = true;
      _selectedCollections.add(collection);
    });
  }

  void _toggleCollectionSelection(String collection) {
    setState(() {
      if (_selectedCollections.contains(collection)) {
        _selectedCollections.remove(collection);
      } else {
        _selectedCollections.add(collection);
      }
    });
  }

  void _exitCollectionSelectionMode() {
    if (!_isCollectionSelectionMode && _selectedCollections.isEmpty) return;
    setState(() {
      _isCollectionSelectionMode = false;
      _selectedCollections.clear();
    });
  }

  void _selectOrDeselectAllCollections() {
    final visible = _visibleCollectionsForCurrentTab();
    if (visible.isEmpty) return;
    final allSelected =
        visible.every((c) => _selectedCollections.contains(c));
    setState(() {
      if (allSelected) {
        _selectedCollections.clear();
      } else {
        _selectedCollections
          ..clear()
          ..addAll(visible);
      }
    });
  }

  Future<void> _renameSelectedCollection() async {
    if (_selectedCollections.length != 1 || _isDeletingCollections) return;
    final oldCollection = _selectedCollections.first;
    final newName = await showRenameCollectionDialog(
      context,
      currentName: oldCollection,
    );
    if (newName == null || !mounted) return;
    if (newName == oldCollection) {
      _exitCollectionSelectionMode();
      return;
    }

    if (_currentTab == Tabs.handwriting) {
      final box = Hive.box<DrawingNote>('drawing_notes_box');
      final matching = box.values
          .where((n) => n.collection == oldCollection && n.isInBox)
          .toList();
      for (final note in matching) {
        note.collection = newName;
        await note.save();
      }
    } else if (_currentTab == Tabs.text) {
      final box = Hive.box<TextNote>('text_note_box');
      final matching = box.values
          .where((n) => n.collection == oldCollection && n.isInBox)
          .toList();
      for (final note in matching) {
        note.collection = newName;
        await note.save();
      }
    }

    if (!mounted) return;
    _exitCollectionSelectionMode();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Renamed collection to "$newName"')),
    );
  }

  Future<void> _deleteSelectedCollections() async {
    if (_selectedCollections.isEmpty || _isDeletingCollections) return;
    final targetCollections = _selectedCollections.toSet();
    final isHandwriting = _currentTab == Tabs.handwriting;

    final drawingNotes = isHandwriting
        ? Hive.box<DrawingNote>('drawing_notes_box')
            .values
            .where((n) => targetCollections.contains(n.collection) && n.isInBox)
            .toList()
        : const <DrawingNote>[];
    final textNotes = !isHandwriting && _currentTab == Tabs.text
        ? Hive.box<TextNote>('text_note_box')
            .values
            .where((n) => targetCollections.contains(n.collection) && n.isInBox)
            .toList()
        : const <TextNote>[];

    final containedCount =
        isHandwriting ? drawingNotes.length : textNotes.length;
    final confirmed = await confirmBulkDeleteDialog(
      context,
      count: targetCollections.length,
      singularLabel: 'collection',
      pluralLabel: 'collections',
      extraDetails:
          'This will permanently delete $containedCount contained ${containedCount == 1 ? "note" : "notes"}.',
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _isDeletingCollections = true;
    });

    try {
      if (isHandwriting) {
        for (final note in drawingNotes) {
          if (note.isInBox) {
            await NoteMetadataStore.deleteDrawingNote(note);
          }
        }
      } else {
        for (final note in textNotes) {
          if (note.isInBox) {
            _textContentCache.remove(note.fileName);
            await NoteMetadataStore.deleteTextNote(note);
          }
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _isDeletingCollections = false;
          _isCollectionSelectionMode = false;
          _selectedCollections.clear();
        });
      }
    }

    if (mounted) {
      final colCount = targetCollections.length;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Deleted $colCount ${colCount == 1 ? "collection" : "collections"}',
          ),
        ),
      );
    }
  }

  Future<void> _warmTextSearchCache() async {
    if (_isWarmingTextCache) return;
    final box = Hive.box<TextNote>('text_note_box');
    final missing = box.values
        .where((note) => !_textContentCache.containsKey(note.fileName))
        .toList();
    if (missing.isEmpty) return;

    _isWarmingTextCache = true;
    try {
      final entries = await Future.wait(
        missing.map((note) async {
          final plain =
              await NoteMetadataStore.readTextNotePlainText(note.fileName);
          return MapEntry(note.fileName, plain.toLowerCase());
        }),
      );
      for (final entry in entries) {
        _textContentCache[entry.key] = entry.value;
      }
      if (mounted && _searchQuery.isNotEmpty) {
        setState(() {});
      }
    } finally {
      _isWarmingTextCache = false;
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  bool _isRecent(DateTime date, DateTime now) {
    return now.difference(date).inDays <= 7;
  }

  bool _matchesNoteFilter({
    required String title,
    required String collection,
    required String fileName,
    required DateTime date,
    required DateTime now,
    String extraSearchableText = '',
  }) {
    if (_smartFilter == SmartFilter.recent && !_isRecent(date, now)) {
      return false;
    }
    final tags = NoteMetadataStore.getTags(fileName);
    if (_selectedTag != null && !tags.contains(_selectedTag)) {
      return false;
    }
    if (_searchQuery.isEmpty) return true;
    final q = _searchQuery.toLowerCase();
    return title.toLowerCase().contains(q) ||
        collection.toLowerCase().contains(q) ||
        tags.any((t) => t.toLowerCase().contains(q)) ||
        (extraSearchableText.isNotEmpty && extraSearchableText.contains(q));
  }

  bool get _hasActiveNoteFilter =>
      _searchQuery.isNotEmpty ||
      _smartFilter != SmartFilter.all ||
      _selectedTag != null;

  String _formatDate(DateTime date) {
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '${date.year}-$m-$d';
  }

  Future<void> _showSettingsDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final isDark = NoteMetadataStore.isDarkMode();
            final hasPin = NoteMetadataStore.getPinCode() != null;

            return AlertDialog(
              title: const Text('Settings & Storage'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Dark Mode'),
                      subtitle: const Text('Comfortable for night studying'),
                      value: isDark,
                      onChanged: (val) async {
                        await NoteMetadataStore.setDarkMode(val);
                        setDialogState(() {});
                      },
                    ),
                    const Divider(height: 24),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        hasPin ? Icons.lock : Icons.lock_open_outlined,
                      ),
                      title: const Text('App PIN Lock'),
                      subtitle: Text(
                        hasPin
                            ? '4-digit PIN is active'
                            : 'Protect private notes offline',
                      ),
                      trailing: TextButton(
                        onPressed: () async {
                          if (hasPin) {
                            await NoteMetadataStore.setPinCode(null);
                            setDialogState(() {});
                          } else {
                            await _showSetPinDialog();
                            setDialogState(() {});
                          }
                        },
                        child: Text(hasPin ? 'Remove' : 'Set PIN'),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showSetPinDialog() async {
    final pinController = TextEditingController();
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Set 4-Digit PIN'),
          content: TextField(
            controller: pinController,
            keyboardType: TextInputType.number,
            maxLength: 4,
            obscureText: true,
            decoration: const InputDecoration(hintText: 'Enter 4 digits'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final pin = pinController.text.trim();
                if (RegExp(r'^\d{4}$').hasMatch(pin)) {
                  await NoteMetadataStore.setPinCode(pin);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                }
              },
              child: const Text('Save PIN'),
            ),
          ],
        ),
      );
    } finally {
      pinController.dispose();
    }
  }

  Future<void> _showAddTaskDialog() async {
    final titleController = TextEditingController();
    final subjectController = TextEditingController();
    DateTime? selectedDueDate;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: const Text('New Study Task'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    hintText: 'e.g. Revise Chapter 4 notes',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: subjectController,
                  decoration: const InputDecoration(
                    hintText: 'Subject (e.g. Biology)',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        selectedDueDate == null
                            ? 'No due date'
                            : 'Due: ${_formatDate(selectedDueDate!)}',
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        final now = DateTime.now();
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: selectedDueDate ?? now,
                          firstDate: DateTime(now.year - 1),
                          lastDate: DateTime(now.year + 5),
                        );
                        if (picked != null) {
                          setDialogState(() {
                            selectedDueDate = picked;
                          });
                        }
                      },
                      icon: const Icon(Icons.calendar_today, size: 18),
                      label: const Text('Due date'),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () async {
                  final title = titleController.text.trim();
                  if (title.isEmpty) return;
                  final subject = subjectController.text.trim().isEmpty
                      ? 'General'
                      : subjectController.text.trim();
                  await NoteMetadataStore.addTask(
                    StudyTask(
                      id: DateTime.now().microsecondsSinceEpoch.toString(),
                      title: title,
                      subject: subject,
                      dueDate: selectedDueDate,
                      createdAt: DateTime.now(),
                    ),
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('Add'),
              ),
            ],
          ),
        ),
      );
    } finally {
      titleController.dispose();
      subjectController.dispose();
    }
  }

  Widget _buildSearchAndFilters(BuildContext context) {
    final usedTags = NoteMetadataStore.getAllUsedTags();

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Column(
        children: [
          TextField(
            controller: _searchController,
            onChanged: (value) {
              _warmTextSearchCache();
              setState(() {
                _searchQuery = value.trim();
                _isCollectionSelectionMode = false;
                _selectedCollections.clear();
              });
            },
            decoration: InputDecoration(
              hintText: 'Search notes, subjects, tags, or typed text...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      onPressed: () {
                        _searchController.clear();
                        setState(() {
                          _searchQuery = '';
                        });
                      },
                      icon: const Icon(Icons.close),
                    )
                  : null,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                ChoiceChip(
                  label: const Text('All'),
                  selected:
                      _smartFilter == SmartFilter.all && _selectedTag == null,
                  onSelected: (_) {
                    setState(() {
                      _smartFilter = SmartFilter.all;
                      _selectedTag = null;
                      _isCollectionSelectionMode = false;
                      _selectedCollections.clear();
                    });
                  },
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  avatar: const Icon(Icons.schedule, size: 16),
                  label: const Text('Recent'),
                  selected: _smartFilter == SmartFilter.recent,
                  onSelected: (selected) {
                    setState(() {
                      _smartFilter =
                          selected ? SmartFilter.recent : SmartFilter.all;
                      _isCollectionSelectionMode = false;
                      _selectedCollections.clear();
                    });
                  },
                ),
                for (final tag in usedTags) ...[
                  const SizedBox(width: 6),
                  FilterChip(
                    label: Text('#$tag'),
                    selected: _selectedTag == tag,
                    onSelected: (selected) {
                      setState(() {
                        _selectedTag = selected ? tag : null;
                        _isCollectionSelectionMode = false;
                        _selectedCollections.clear();
                      });
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCollectionCard({
    required BuildContext context,
    required String collectionKey,
    required int noteCount,
    required Color avatarBgColor,
    required Color avatarIconColor,
    required VoidCallback onOpen,
  }) {
    final palette = KittyPalette.of(context);
    final isSelected =
        _isCollectionSelectionMode && _selectedCollections.contains(collectionKey);
    final displayName =
        collectionKey.isEmpty ? 'Uncategorized' : collectionKey;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: isSelected
          ? palette.softGinger.withValues(alpha: 0.35)
          : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: isSelected ? palette.primaryGinger : palette.borderColor,
          width: isSelected ? 1.8 : 1.0,
        ),
      ),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: avatarBgColor,
          child: Icon(
            Icons.folder_outlined,
            color: avatarIconColor,
          ),
        ),
        title: Text(
          displayName,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          '$noteCount ${noteCount == 1 ? "note" : "notes"}',
        ),
        trailing: _isCollectionSelectionMode
            ? Checkbox(
                value: isSelected,
                onChanged: (_) => _toggleCollectionSelection(collectionKey),
              )
            : const Icon(Icons.chevron_right),
        onLongPress: () {
          if (_isCollectionSelectionMode) {
            _toggleCollectionSelection(collectionKey);
          } else {
            _enterCollectionSelectionMode(collectionKey);
          }
        },
        onTap: () {
          if (_isCollectionSelectionMode) {
            _toggleCollectionSelection(collectionKey);
          } else {
            onOpen();
          }
        },
      ),
    );
  }

  Widget _buildNotesTab<T extends HiveObject>({
    required Box<T> box,
    required String emptyTitle,
    required String emptySubtitle,
    required String emptyFilterTitle,
    required IconData defaultIcon,
    required bool usePrimaryContainer,
    required String Function(T item) getTitle,
    required String Function(T item) getCollection,
    required String Function(T item) getFileName,
    required DateTime Function(T item) getDate,
    String Function(T item)? getExtraSearchText,
    required void Function(T item) onOpenNote,
    required void Function(String collectionName) onOpenCollection,
  }) {
    return ValueListenableBuilder<Box<T>>(
      valueListenable: box.listenable(),
      builder: (context, Box<T> liveBox, _) {
        if (liveBox.values.isEmpty) {
          return KittyEmptyState(
            title: emptyTitle,
            subtitle: emptySubtitle,
          );
        }

        final scheme = Theme.of(context).colorScheme;
        final avatarBg = usePrimaryContainer
            ? scheme.primaryContainer
            : scheme.secondaryContainer;
        final avatarFg = usePrimaryContainer
            ? scheme.onPrimaryContainer
            : scheme.onSecondaryContainer;

        final allNotes = liveBox.values.toList();

        if (_hasActiveNoteFilter) {
          final now = DateTime.now();
          final filtered = allNotes
              .where(
                (note) => _matchesNoteFilter(
                  title: getTitle(note),
                  collection: getCollection(note),
                  fileName: getFileName(note),
                  date: getDate(note),
                  now: now,
                  extraSearchableText: getExtraSearchText?.call(note) ?? '',
                ),
              )
              .toList()
            ..sort((a, b) {
              final pinA =
                  NoteMetadataStore.isPinned(getFileName(a)) ? 0 : 1;
              final pinB =
                  NoteMetadataStore.isPinned(getFileName(b)) ? 0 : 1;
              if (pinA != pinB) return pinA.compareTo(pinB);
              return getDate(b).compareTo(getDate(a));
            });

          if (filtered.isEmpty) {
            return KittyEmptyState(
              title: emptyFilterTitle,
              subtitle: 'Try a different search term or filter.',
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
            itemCount: filtered.length,
            itemBuilder: (context, index) {
              final note = filtered[index];
              final fileName = getFileName(note);
              final collection = getCollection(note);
              final isPinned = NoteMetadataStore.isPinned(fileName);
              final tags = NoteMetadataStore.getTags(fileName);

              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: avatarBg,
                    child: Icon(
                      isPinned ? Icons.push_pin : defaultIcon,
                      color: avatarFg,
                    ),
                  ),
                  title: Text(
                    getTitle(note),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${collection.isEmpty ? "Uncategorized" : collection} • ${_formatDate(getDate(note))}',
                      ),
                      if (tags.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Wrap(
                            spacing: 4,
                            children: tags
                                .map(
                                  (t) => Chip(
                                    label: Text('#$t'),
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                    ],
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => onOpenNote(note),
                ),
              );
            },
          );
        }

        // Single O(N) pass to compute note counts per collection.
        final collectionCounts = <String, int>{};
        for (final note in allNotes) {
          final col = getCollection(note);
          collectionCounts[col] = (collectionCounts[col] ?? 0) + 1;
        }
        final collections = collectionCounts.keys.toList()..sort();

        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
          itemCount: collections.length,
          itemBuilder: (context, index) {
            final collection = collections[index];
            return _buildCollectionCard(
              context: context,
              collectionKey: collection,
              noteCount: collectionCounts[collection] ?? 0,
              avatarBgColor: avatarBg,
              avatarIconColor: avatarFg,
              onOpen: () => onOpenCollection(collection),
            );
          },
        );
      },
    );
  }

  Widget _buildDrawingTab() {
    return _buildNotesTab<DrawingNote>(
      box: Hive.box<DrawingNote>('drawing_notes_box'),
      emptyTitle: 'No handwritten notes yet',
      emptySubtitle: 'Tap + to sketch diagrams, formulas, or lecture notes.',
      emptyFilterTitle: 'No matching drawings',
      defaultIcon: Icons.draw_outlined,
      usePrimaryContainer: true,
      getTitle: (n) => n.title,
      getCollection: (n) => n.collection,
      getFileName: (n) => n.fileName,
      getDate: (n) => n.date,
      onOpenNote: (note) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => Drawingscreen(
              note: note,
              fileName: note.fileName,
            ),
          ),
        );
      },
      onOpenCollection: (collection) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => CollectionDrawings(collectionName: collection),
          ),
        );
      },
    );
  }

  Widget _buildTextTab() {
    return _buildNotesTab<TextNote>(
      box: Hive.box<TextNote>('text_note_box'),
      emptyTitle: 'No text notes saved yet',
      emptySubtitle: 'Tap + to type formatted notes, outlines, or checklists.',
      emptyFilterTitle: 'No matching text notes',
      defaultIcon: Icons.description_outlined,
      usePrimaryContainer: false,
      getTitle: (n) => n.title,
      getCollection: (n) => n.collection,
      getFileName: (n) => n.fileName,
      getDate: (n) => n.date,
      getExtraSearchText: (n) => _textContentCache[n.fileName] ?? '',
      onOpenNote: (note) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => TextEditorContainer(
              note: note,
              fileName: note.fileName,
            ),
          ),
        ).then((_) {
          _textContentCache.remove(note.fileName);
          _warmTextSearchCache();
        });
      },
      onOpenCollection: (collectionName) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => CollectionNotes(collectionName: collectionName),
          ),
        ).then((_) {
          _textContentCache.clear();
          _warmTextSearchCache();
        });
      },
    );
  }

  Widget _buildTasksTab() {
    final tasks = NoteMetadataStore.getTasks().where((t) {
      if (_searchQuery.isEmpty) return true;
      final q = _searchQuery.toLowerCase();
      return t.title.toLowerCase().contains(q) ||
          t.subject.toLowerCase().contains(q);
    }).toList();

    if (tasks.isEmpty) {
      return const KittyEmptyState(
        title: 'No study tasks yet',
        subtitle: 'Tap + to add assignments, exam prep, or homework tasks.',
      );
    }

    final completedCount = tasks.where((t) => t.isDone).length;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    return Column(
      children: [
        if (completedCount > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 12, 0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '$completedCount completed',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                TextButton.icon(
                  onPressed: () => NoteMetadataStore.clearCompletedTasks(),
                  icon: const Icon(Icons.clear_all, size: 18),
                  label: const Text('Clear completed'),
                ),
              ],
            ),
          ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
            itemCount: tasks.length,
            itemBuilder: (context, index) {
              final task = tasks[index];
              final isOverdue = !task.isDone &&
                  task.dueDate != null &&
                  task.dueDate!.isBefore(today);

              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: CheckboxListTile(
                  value: task.isDone,
                  onChanged: (_) => NoteMetadataStore.toggleTask(task.id),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    task.title,
                    style: TextStyle(
                      decoration:
                          task.isDone ? TextDecoration.lineThrough : null,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  subtitle: Text(
                    task.dueDate == null
                        ? task.subject
                        : '${task.subject} • Due ${_formatDate(task.dueDate!)}',
                    style: TextStyle(
                      color: isOverdue
                          ? Theme.of(context).colorScheme.error
                          : null,
                    ),
                  ),
                  secondary: IconButton(
                    tooltip: 'Delete task',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => NoteMetadataStore.deleteTask(task.id),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  TabBar _buildTabBar({required bool clearSelectionOnTap}) {
    return TabBar(
      controller: _tabController,
      tabs: const [
        Tab(
          icon: Icon(Icons.draw_outlined, size: 20),
          text: 'Handwriting',
        ),
        Tab(
          icon: Icon(Icons.description_outlined, size: 20),
          text: 'Text Notes',
        ),
        Tab(
          icon: Icon(Icons.checklist_rounded, size: 20),
          text: 'Study Tasks',
        ),
      ],
      onTap: (index) {
        setState(() {
          _currentTab = Tabs.values[index];
          if (clearSelectionOnTap) {
            _isCollectionSelectionMode = false;
            _selectedCollections.clear();
          }
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Box<dynamic>>(
      valueListenable: NoteMetadataStore.listenable(),
      builder: (context, _, _) {
        final isDark = NoteMetadataStore.isDarkMode();
        final visibleCollections = _visibleCollectionsForCurrentTab();
        final allSelected = visibleCollections.isNotEmpty &&
            visibleCollections.every((c) => _selectedCollections.contains(c));

        return PopScope(
          canPop: !_isCollectionSelectionMode,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _isCollectionSelectionMode) {
              _exitCollectionSelectionMode();
            }
          },
          child: Scaffold(
            appBar: _isCollectionSelectionMode
                ? AppBar(
                    leading: IconButton(
                      tooltip: 'Cancel',
                      onPressed: _exitCollectionSelectionMode,
                      icon: const Icon(Icons.close),
                    ),
                    title: Text(
                      '${_selectedCollections.length} selected',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    actions: [
                      IconButton(
                        tooltip: allSelected ? 'Deselect All' : 'Select All',
                        onPressed: _selectOrDeselectAllCollections,
                        icon: Icon(
                          allSelected ? Icons.deselect : Icons.select_all,
                        ),
                      ),
                      if (_selectedCollections.length == 1)
                        IconButton(
                          tooltip: 'Rename collection',
                          onPressed: _isDeletingCollections
                              ? null
                              : _renameSelectedCollection,
                          icon: const Icon(Icons.drive_file_rename_outline),
                        ),
                      IconButton(
                        tooltip: 'Delete selected',
                        onPressed: (_selectedCollections.isEmpty ||
                                _isDeletingCollections)
                            ? null
                            : _deleteSelectedCollections,
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                    bottom: _buildTabBar(clearSelectionOnTap: true),
                  )
                : AppBar(
                    title: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        KittyAvatar(size: 32, mood: KittyMood.peek),
                        SizedBox(width: 10),
                        Text(
                          'Note P n P',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                    actions: [
                      IconButton(
                        tooltip: isDark
                            ? 'Switch to light mode'
                            : 'Switch to dark mode',
                        onPressed: () => NoteMetadataStore.setDarkMode(!isDark),
                        icon: Icon(
                          isDark
                              ? Icons.light_mode_outlined
                              : Icons.dark_mode_outlined,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Settings',
                        onPressed: _showSettingsDialog,
                        icon: const Icon(Icons.settings_outlined),
                      ),
                    ],
                    bottom: _buildTabBar(clearSelectionOnTap: false),
                  ),
            body: Column(
              children: [
                _buildSearchAndFilters(context),
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildDrawingTab(),
                      _buildTextTab(),
                      _buildTasksTab(),
                    ],
                  ),
                ),
              ],
            ),
            floatingActionButton: _isCollectionSelectionMode
                ? null
                : FloatingActionButton.extended(
                    onPressed: () {
                      switch (_currentTab) {
                        case Tabs.handwriting:
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const Drawingscreen(),
                            ),
                          );
                          break;
                        case Tabs.text:
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const TextEditorContainer(),
                            ),
                          ).then((_) => _warmTextSearchCache());
                          break;
                        case Tabs.tasks:
                          _showAddTaskDialog();
                          break;
                      }
                    },
                    icon: const Icon(Icons.add),
                    label: Text(
                      _currentTab == Tabs.handwriting
                          ? 'New Drawing'
                          : _currentTab == Tabs.text
                              ? 'New Note'
                              : 'Add Task',
                    ),
                  ),
          ),
        );
      },
    );
  }
}
