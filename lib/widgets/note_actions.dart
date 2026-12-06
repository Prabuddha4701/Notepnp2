import 'package:flutter/material.dart';
import 'package:notepnp/services/note_metadata_store.dart';
import 'package:notepnp/theme/kitty_theme.dart';
import 'package:notepnp/widgets/kitty_widgets.dart';

String formatNoteDate(DateTime date) {
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  final h = date.hour.toString().padLeft(2, '0');
  final min = date.minute.toString().padLeft(2, '0');
  return '${date.year}-$m-$d • $h:$min';
}

Future<({String title, String collection})?> showRenameMoveDialog(
  BuildContext context, {
  required String currentTitle,
  required String currentCollection,
}) async {
  final titleController = TextEditingController(text: currentTitle);
  final collectionController = TextEditingController(text: currentCollection);

  try {
    return await showDialog<({String title, String collection})>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename / Move Note'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleController,
              decoration: const InputDecoration(labelText: 'Title'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: collectionController,
              decoration: const InputDecoration(labelText: 'Notebook / Folder'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final title = titleController.text.trim();
              if (title.isEmpty) return;
              final col = collectionController.text.trim().isEmpty
                  ? 'General'
                  : collectionController.text.trim();
              Navigator.of(ctx).pop((title: title, collection: col));
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  } finally {
    titleController.dispose();
    collectionController.dispose();
  }
}

Future<void> showEditTagsDialog(BuildContext context, String fileName) async {
  final existingTags = NoteMetadataStore.getTags(fileName);
  final tagsController = TextEditingController(text: existingTags.join(', '));
  const suggestions = ['lecture', 'exam', 'homework', 'important', 'summary'];

  try {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Edit Tags'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: tagsController,
                decoration: const InputDecoration(
                  hintText: 'Comma separated, e.g. exam, ch1',
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Quick tags:',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: suggestions.map((tag) {
                  final current = tagsController.text
                      .split(',')
                      .map((e) => e.trim())
                      .where((e) => e.isNotEmpty)
                      .toList();
                  final hasTag = current.contains(tag);
                  return ActionChip(
                    label: Text('#$tag'),
                    avatar: Icon(
                      hasTag ? Icons.check : Icons.add,
                      size: 16,
                    ),
                    onPressed: () {
                      if (hasTag) {
                        current.remove(tag);
                      } else {
                        current.add(tag);
                      }
                      setDialogState(() {
                        tagsController.text = current.join(', ');
                      });
                    },
                  );
                }).toList(),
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
                final tags = tagsController.text
                    .split(',')
                    .map((t) => t.trim())
                    .toList();
                await NoteMetadataStore.setTags(fileName, tags);
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  } finally {
    tagsController.dispose();
  }
}

Future<bool> confirmDeleteNote(BuildContext context, String title) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Delete Note?'),
      content: Text('Delete "$title"? This cannot be undone.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  return result == true;
}

Future<bool> confirmBulkDeleteDialog(
  BuildContext context, {
  required int count,
  required String singularLabel,
  required String pluralLabel,
  String? extraDetails,
}) async {
  final palette = KittyPalette.of(context);
  final itemWord = count == 1 ? singularLabel : pluralLabel;
  final message = extraDetails == null || extraDetails.isEmpty
      ? 'Delete $count selected $itemWord? This cannot be undone.'
      : 'Delete $count selected $itemWord?\n\n$extraDetails\n\nThis cannot be undone.';

  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Delete $count $itemWord?'),
      content: KittyError(message: message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: palette.error,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  return result == true;
}

Future<String?> showRenameCollectionDialog(
  BuildContext context, {
  required String currentName,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _RenameCollectionDialog(currentName: currentName),
  );
}

class _RenameCollectionDialog extends StatefulWidget {
  final String currentName;

  const _RenameCollectionDialog({required this.currentName});

  @override
  State<_RenameCollectionDialog> createState() =>
      _RenameCollectionDialogState();
}

class _RenameCollectionDialogState extends State<_RenameCollectionDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.currentName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename Collection'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Collection Name',
          hintText: 'e.g. Physics',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final next = _controller.text.trim();
            if (next.isEmpty) return;
            Navigator.of(context).pop(next);
          },
          child: const Text('Rename'),
        ),
      ],
    );
  }
}

class NoteSelectionAppBar extends StatelessWidget
    implements PreferredSizeWidget {
  final int selectedCount;
  final bool allSelected;
  final bool isDeleting;
  final VoidCallback onCancel;
  final VoidCallback onToggleSelectAll;
  final VoidCallback onDelete;

  const NoteSelectionAppBar({
    super.key,
    required this.selectedCount,
    required this.allSelected,
    required this.isDeleting,
    required this.onCancel,
    required this.onToggleSelectAll,
    required this.onDelete,
  });

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      leading: IconButton(
        tooltip: 'Cancel',
        onPressed: onCancel,
        icon: const Icon(Icons.close),
      ),
      title: Text(
        '$selectedCount selected',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      actions: [
        IconButton(
          tooltip: allSelected ? 'Deselect All' : 'Select All',
          onPressed: onToggleSelectAll,
          icon: Icon(allSelected ? Icons.deselect : Icons.select_all),
        ),
        IconButton(
          tooltip: 'Delete selected',
          onPressed: (selectedCount == 0 || isDeleting) ? null : onDelete,
          icon: const Icon(Icons.delete_outline),
        ),
      ],
    );
  }
}
