import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:notepnp/services/note_metadata_store.dart';
import 'package:notepnp/theme/kitty_theme.dart';
import 'package:notepnp/widgets/kitty_widgets.dart';
import 'package:notepnp/widgets/note_actions.dart';

/// Shared collection items screen supporting multi-selection, pinning, tagging,
/// renaming/moving, and bulk deletion for both text notes and drawing notes.
class CollectionItemsView<T extends HiveObject> extends StatefulWidget {
  final String collectionName;
  final Box<T> box;
  final String Function(T item) getTitle;
  final String Function(T item) getCollection;
  final String Function(T item) getFileName;
  final DateTime Function(T item) getDate;
  final Future<void> Function(T item, String title, String collection)
      onRenameMove;
  final Future<void> Function(T item) onDeleteItem;
  final Widget Function(T item) buildOpenPage;
  final Widget Function(String collectionName) buildCreatePage;
  final String singularLabel;
  final String pluralLabel;
  final String emptyTitle;
  final String emptySubtitle;
  final String fabTooltipPrefix;
  final IconData defaultIcon;
  final bool usePrimaryContainer;

  const CollectionItemsView({
    super.key,
    required this.collectionName,
    required this.box,
    required this.getTitle,
    required this.getCollection,
    required this.getFileName,
    required this.getDate,
    required this.onRenameMove,
    required this.onDeleteItem,
    required this.buildOpenPage,
    required this.buildCreatePage,
    required this.singularLabel,
    required this.pluralLabel,
    required this.emptyTitle,
    required this.emptySubtitle,
    required this.fabTooltipPrefix,
    required this.defaultIcon,
    required this.usePrimaryContainer,
  });

  @override
  State<CollectionItemsView<T>> createState() => _CollectionItemsViewState<T>();
}

class _CollectionItemsViewState<T extends HiveObject>
    extends State<CollectionItemsView<T>> {
  bool _isSelectionMode = false;
  final Set<String> _selectedFileNames = <String>{};
  bool _isDeleting = false;

  void _enterSelectionMode(String fileName) {
    setState(() {
      _isSelectionMode = true;
      _selectedFileNames.add(fileName);
    });
  }

  void _toggleSelection(String fileName) {
    setState(() {
      if (!_selectedFileNames.remove(fileName)) {
        _selectedFileNames.add(fileName);
      }
    });
  }

  void _exitSelectionMode() {
    if (!_isSelectionMode && _selectedFileNames.isEmpty) return;
    setState(() {
      _isSelectionMode = false;
      _selectedFileNames.clear();
    });
  }

  void _toggleSelectAll(List<T> notes) {
    if (notes.isEmpty) return;
    final allSelected =
        notes.every((n) => _selectedFileNames.contains(widget.getFileName(n)));
    setState(() {
      _selectedFileNames.clear();
      if (!allSelected) {
        _selectedFileNames.addAll(notes.map(widget.getFileName));
      }
    });
  }

  Future<void> _deleteSelectedNotes(List<T> visibleNotes) async {
    if (_selectedFileNames.isEmpty || _isDeleting) return;
    final notesToDelete = visibleNotes
        .where((n) =>
            _selectedFileNames.contains(widget.getFileName(n)) && n.isInBox)
        .toList();
    if (notesToDelete.isEmpty) {
      _exitSelectionMode();
      return;
    }

    final confirmed = await confirmBulkDeleteDialog(
      context,
      count: notesToDelete.length,
      singularLabel: widget.singularLabel,
      pluralLabel: widget.pluralLabel,
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _isDeleting = true;
    });

    try {
      for (final note in notesToDelete) {
        if (note.isInBox) {
          await widget.onDeleteItem(note);
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _isDeleting = false;
          _isSelectionMode = false;
          _selectedFileNames.clear();
        });
      }
    }

    if (mounted) {
      final count = notesToDelete.length;
      final label = count == 1 ? widget.singularLabel : widget.pluralLabel;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Deleted $count $label')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final displayCollection =
        widget.collectionName.isEmpty ? 'Uncategorized' : widget.collectionName;
    final palette = KittyPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final avatarBg = widget.usePrimaryContainer
        ? scheme.primaryContainer
        : scheme.secondaryContainer;
    final avatarFg = widget.usePrimaryContainer
        ? scheme.onPrimaryContainer
        : scheme.onSecondaryContainer;

    return ValueListenableBuilder<Box<dynamic>>(
      valueListenable: NoteMetadataStore.listenable(),
      builder: (context, _, _) {
        return ValueListenableBuilder<Box<T>>(
          valueListenable: widget.box.listenable(),
          builder: (context, Box<T> box, _) {
            final allNotes = box.values
                .where(
                    (note) => widget.getCollection(note) == widget.collectionName)
                .toList()
              ..sort((a, b) {
                final pinA =
                    NoteMetadataStore.isPinned(widget.getFileName(a)) ? 0 : 1;
                final pinB =
                    NoteMetadataStore.isPinned(widget.getFileName(b)) ? 0 : 1;
                if (pinA != pinB) return pinA.compareTo(pinB);
                return widget.getDate(b).compareTo(widget.getDate(a));
              });

            final visibleFileNames =
                allNotes.map(widget.getFileName).toSet();
            final effectiveSelectedCount = _selectedFileNames
                .where(visibleFileNames.contains)
                .length;
            final allSelected = allNotes.isNotEmpty &&
                effectiveSelectedCount == allNotes.length;

            return PopScope(
              canPop: !_isSelectionMode,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop && _isSelectionMode) {
                  _exitSelectionMode();
                }
              },
              child: Scaffold(
                appBar: _isSelectionMode
                    ? NoteSelectionAppBar(
                        selectedCount: effectiveSelectedCount,
                        allSelected: allSelected,
                        isDeleting: _isDeleting,
                        onCancel: _exitSelectionMode,
                        onToggleSelectAll: () => _toggleSelectAll(allNotes),
                        onDelete: () => _deleteSelectedNotes(allNotes),
                      )
                    : AppBar(title: Text(displayCollection)),
                body: allNotes.isEmpty
                    ? KittyEmptyState(
                        title: widget.emptyTitle,
                        subtitle: widget.emptySubtitle,
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
                        itemCount: allNotes.length,
                        itemBuilder: (context, index) {
                          final note = allNotes[index];
                          final fileName = widget.getFileName(note);
                          final title = widget.getTitle(note);
                          final isPinned = NoteMetadataStore.isPinned(fileName);
                          final tags = NoteMetadataStore.getTags(fileName);
                          final isSelected = _isSelectionMode &&
                              _selectedFileNames.contains(fileName);

                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            color: isSelected
                                ? palette.softGinger.withValues(alpha: 0.35)
                                : null,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                              side: BorderSide(
                                color: isSelected
                                    ? palette.primaryGinger
                                    : palette.borderColor,
                                width: isSelected ? 1.8 : 1.0,
                              ),
                            ),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: avatarBg,
                                child: Icon(
                                  isPinned
                                      ? Icons.push_pin
                                      : widget.defaultIcon,
                                  color: avatarFg,
                                ),
                              ),
                              title: Text(
                                title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(formatNoteDate(widget.getDate(note))),
                                  if (tags.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Wrap(
                                        spacing: 4,
                                        children: tags
                                            .map(
                                              (t) => Chip(
                                                label: Text('#$t'),
                                                visualDensity:
                                                    VisualDensity.compact,
                                                padding: EdgeInsets.zero,
                                              ),
                                            )
                                            .toList(),
                                      ),
                                    ),
                                ],
                              ),
                              trailing: _isSelectionMode
                                  ? Checkbox(
                                      value: isSelected,
                                      onChanged: (_) =>
                                          _toggleSelection(fileName),
                                    )
                                  : PopupMenuButton<String>(
                                      onSelected: (action) async {
                                        if (action == 'pin') {
                                          await NoteMetadataStore.togglePin(
                                            fileName,
                                          );
                                        } else if (action == 'rename') {
                                          final updated =
                                              await showRenameMoveDialog(
                                            context,
                                            currentTitle: title,
                                            currentCollection:
                                                widget.getCollection(note),
                                          );
                                          if (updated != null) {
                                            await widget.onRenameMove(
                                              note,
                                              updated.title,
                                              updated.collection,
                                            );
                                          }
                                        } else if (action == 'tags') {
                                          await showEditTagsDialog(
                                            context,
                                            fileName,
                                          );
                                        } else if (action == 'delete') {
                                          final ok = await confirmDeleteNote(
                                            context,
                                            title,
                                          );
                                          if (ok) {
                                            await widget.onDeleteItem(note);
                                          }
                                        }
                                      },
                                      itemBuilder: (_) => [
                                        PopupMenuItem(
                                          value: 'pin',
                                          child: Text(
                                            isPinned ? 'Unpin' : 'Pin note',
                                          ),
                                        ),
                                        const PopupMenuItem(
                                          value: 'rename',
                                          child: Text('Rename / Move'),
                                        ),
                                        const PopupMenuItem(
                                          value: 'tags',
                                          child: Text('Edit tags'),
                                        ),
                                        const PopupMenuItem(
                                          value: 'delete',
                                          child: Text('Delete'),
                                        ),
                                      ],
                                    ),
                              onLongPress: () {
                                if (_isSelectionMode) {
                                  _toggleSelection(fileName);
                                } else {
                                  _enterSelectionMode(fileName);
                                }
                              },
                              onTap: () {
                                if (_isSelectionMode) {
                                  _toggleSelection(fileName);
                                } else {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          widget.buildOpenPage(note),
                                    ),
                                  );
                                }
                              },
                            ),
                          );
                        },
                      ),
                floatingActionButton: _isSelectionMode
                    ? null
                    : FloatingActionButton(
                        tooltip: '${widget.fabTooltipPrefix} $displayCollection',
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  widget.buildCreatePage(widget.collectionName),
                            ),
                          );
                        },
                        child: const Icon(Icons.add),
                      ),
              ),
            );
          },
        );
      },
    );
  }
}
