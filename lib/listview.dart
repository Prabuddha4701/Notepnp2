import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:notepnp/models/textnote.dart';
import 'package:notepnp/services/note_metadata_store.dart';
import 'package:notepnp/texteditor.dart';
import 'package:notepnp/widgets/collection_items_view.dart';

class CollectionNotes extends StatelessWidget {
  final String collectionName;
  const CollectionNotes({super.key, required this.collectionName});

  @override
  Widget build(BuildContext context) {
    return CollectionItemsView<TextNote>(
      collectionName: collectionName,
      box: Hive.box<TextNote>('text_note_box'),
      getTitle: (note) => note.title,
      getCollection: (note) => note.collection,
      getFileName: (note) => note.fileName,
      getDate: (note) => note.date,
      onRenameMove: (note, title, collection) async {
        note
          ..title = title
          ..collection = collection
          ..date = DateTime.now();
        await note.save();
      },
      onDeleteItem: NoteMetadataStore.deleteTextNote,
      buildOpenPage: (note) => TextEditorContainer(
        note: note,
        fileName: note.fileName,
      ),
      buildCreatePage: (collection) => TextEditorContainer(
        initialCollection: collection,
      ),
      singularLabel: 'note',
      pluralLabel: 'notes',
      emptyTitle: 'No notes in this notebook yet.',
      emptySubtitle: 'Tap + to start a new text note with Kitty.',
      fabTooltipPrefix: 'New text note in',
      defaultIcon: Icons.description_outlined,
      usePrimaryContainer: false,
    );
  }
}
