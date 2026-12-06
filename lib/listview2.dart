import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:notepnp/Drawingscreen.dart';
import 'package:notepnp/models/note.dart';
import 'package:notepnp/services/note_metadata_store.dart';
import 'package:notepnp/widgets/collection_items_view.dart';

class CollectionDrawings extends StatelessWidget {
  final String collectionName;
  const CollectionDrawings({super.key, required this.collectionName});

  @override
  Widget build(BuildContext context) {
    return CollectionItemsView<DrawingNote>(
      collectionName: collectionName,
      box: Hive.box<DrawingNote>('drawing_notes_box'),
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
      onDeleteItem: NoteMetadataStore.deleteDrawingNote,
      buildOpenPage: (note) => Drawingscreen(
        note: note,
        fileName: note.fileName,
      ),
      buildCreatePage: (collection) => Drawingscreen(
        initialCollection: collection,
      ),
      singularLabel: 'drawing',
      pluralLabel: 'drawings',
      emptyTitle: 'No drawings in this notebook yet.',
      emptySubtitle: 'Tap + to sketch your ideas in this notebook.',
      fabTooltipPrefix: 'New drawing in',
      defaultIcon: Icons.draw_outlined,
      usePrimaryContainer: true,
    );
  }
}
