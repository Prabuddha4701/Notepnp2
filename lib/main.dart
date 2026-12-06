import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:notepnp/Home.dart';
import 'package:notepnp/Spalshscreen.dart';
import 'package:notepnp/models/note.dart';
import 'package:notepnp/models/textnote.dart';
import 'package:notepnp/services/note_metadata_store.dart';
import 'package:notepnp/theme/kitty_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();

  Hive.registerAdapter(DrawingNoteAdapter());
  Hive.registerAdapter(TextNoteAdapter());

  await Hive.openBox<DrawingNote>('drawing_notes_box');
  await Hive.openBox<TextNote>('text_note_box');
  await Hive.openBox<dynamic>(NoteMetadataStore.boxName);

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Box<dynamic>>(
      valueListenable: NoteMetadataStore.listenable(
        keys: const [NoteMetadataStore.darkModeKey],
      ),
      builder: (context, _, _) {
        final isDark = NoteMetadataStore.isDarkMode();
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'Note P n P',
          themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
          theme: KittyTheme.light(),
          darkTheme: KittyTheme.dark(),
          initialRoute: '/',
          routes: {
            '/': (context) => const Spalshscreen(),
            '/home': (context) => const Homescreen(),
          },
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            FlutterQuillLocalizations.delegate,
          ],
        );
      },
    );
  }
}
