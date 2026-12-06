# Note P n P

An offline-first Flutter note-taking, handwriting, and study productivity app with a warm **Kitty** (ginger cat) visual identity.

## Features

### Handwriting & Drawing Canvas
- **Tools**: Pen, Highlighter (rendered cleanly underneath pen ink), Eraser, and Pan & Zoom (`InteractiveViewer`, `0.5x`–`3.5x`).
- **Stroke & Color Controls**: Per-tool stroke width presets, quick ink colors, a full color picker, and 8 persistent MRU recent colors (`NoteMetadataStore`).
- **Shape Assist**: Optional automatic snapping for lines, circles, triangles, rectangles, stars, and hearts (`ShapeAssist`).
- **Paper & Canvas Options**: Blank, Ruled, Grid (Small / Medium / Large), and Dotted templates; Light & Dark paper modes; custom paper background and ruler/grid colors; Stylus-Only Draw mode; expandable multi-page scrolling canvas with a custom scrollbar.
- **Image Import & Export**: Import local images onto the canvas, long-press/drag to move or resize, reorder in front of or behind strokes, and export as **PNG** (with optional transparent background) or **JPEG** to `DCIM/Notepnp` via `MediaService`.
- **Offline Handwriting Recognition**: Convert handwritten strokes to text using Google ML Kit Digital Ink Recognition (`google_mlkit_digital_ink_recognition`) across English (US/UK), Spanish, French, German, and Hindi, with alternative candidates, text editing, clipboard copy, Study Task creation, and direct export to the Text Editor.

### Rich Text Notes
- Powered by `flutter_quill` with grouped toolbar controls (History, Text formatting, Color, Lists & Alignment, and Tools).
- Embedded local image support with full-screen zoom preview and quick removal.
- Live word/character counters, plain-text copy, and line-to-task conversion.

### Organization, Search & Study Productivity
- **Notebooks / Collections**: Separate notebooks for handwritten notes and text notes, with multi-selection, collection renaming, and bulk deletion.
- **Note Actions**: Pin important notes, rename/move between notebooks, tag notes (`#lecture`, `#exam`, etc.), and bulk-delete items inside collections.
- **Search & Smart Filters**: Search across note titles, notebook names, tags, and typed note content, plus `All`, `Recent` (last 7 days), and tag filter chips.
- **Study Tasks**: Create tasks with subjects and optional due dates, track completion, highlight overdue tasks, and clear completed items.
- **Appearance & Privacy**: Light and Dark themes (`KittyTheme`) and an optional 4-digit offline PIN lock screen (`PinLockScreen`).

## Project Structure

```text
lib/
├── main.dart                                # App entry point, Hive initialization, theme listener
├── Spalshscreen.dart                        # Animated Kitty splash screen & PIN/Home routing
├── pin_lock_screen.dart                     # 4-digit offline PIN unlock screen
├── Home.dart                                # 3-tab hub (Handwriting, Text Notes, Study Tasks) + search/filters
├── Drawingscreen.dart                       # Drawing canvas, Notecanvas painter, image overlay, export & OCR UI
├── texteditor.dart                          # Flutter Quill rich-text editor with image embeds
├── listview.dart                            # CollectionNotes (text notes inside a notebook)
├── listview2.dart                           # CollectionDrawings (drawings inside a notebook)
├── models/
│   ├── canvas_image.dart                    # Canvas image placement & z-order model
│   ├── note.dart / note.g.dart              # Hive DrawingNote model & adapter
│   ├── strokes.dart                         # Stroke points, timestamps, color, width, highlighter flag
│   └── textnote.dart / textnote.g.dart      # Hive TextNote model & adapter
├── services/
│   ├── handwriting_recognition_service.dart # ML Kit Digital Ink recognition wrapper & line segmentation
│   ├── media_service.dart                   # Platform channel bridge for image picking & Gallery export
│   └── note_metadata_store.dart             # Hive metadata store (theme, PIN, pins, tags, paper prefs, tasks)
├── theme/
│   └── kitty_theme.dart                     # KittyPalette & ThemeData definitions (light & dark)
├── utils/
│   └── shape_assist.dart                    # Geometric stroke-to-shape snapping
└── widgets/
    ├── collection_items_view.dart           # Shared multi-select collection list view
    ├── kitty_widgets.dart                   # Vector-drawn Kitty mascot illustrations & status widgets
    └── note_actions.dart                    # Shared rename/move, tag editor, delete dialogs & selection bar
```

## Tech Stack

- **Framework**: Flutter (Dart SDK `^3.10.4`)
- **Local Storage**: `hive` & `hive_flutter`, `path_provider`
- **Rich Text**: `flutter_quill`
- **Handwriting OCR**: `google_mlkit_digital_ink_recognition`
- **Color Picker**: `flutter_colorpicker`

## Getting Started

1. **Install dependencies**
   ```bash
   flutter pub get
   ```
2. **Run the app**
   ```bash
   flutter run
   ```
3. **Analyze & run tests**
   ```bash
   flutter analyze
   flutter test
   ```

## Launcher Icons

Custom ginger cat ("Kitty") launcher icons are configured across Android (adaptive foreground/background in `android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml` and legacy mipmaps), iOS, macOS, Web (`web/icons/`, `web/favicon.png`, `web/manifest.json`), and Windows (`windows/runner/resources/app_icon.ico`).
