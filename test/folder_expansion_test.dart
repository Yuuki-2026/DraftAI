import 'package:draft_ai/core/presentation/design.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/domain/ports.dart';
import 'package:draft_ai/features/notes/presentation/controller.dart';
import 'package:draft_ai/features/notes/presentation/library_page.dart';
import 'package:draft_ai/features/notes/presentation/note_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart' as q;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ai_adapter_test.dart' show IdentityStub;
import 'support/memory_notes.dart';

class _Speech extends Fake implements SpeechService {
  @override
  Future<void> stop() async {}
}

Future<void> _openLibrary(
  WidgetTester tester, {
  String mathFolder = 'Matemáticas',
  String language = 'es',
  Size size = const Size(420, 1050),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final notes = MemoryNotes();
  addTearDown(notes.close);
  final date = DateTime(2026, 11, 29);
  for (final (id, name, count) in [
    ('m', 'Matemáticas', 7),
    ('f', 'Física', 8),
  ]) {
    notes.folders[id] = Folder(id, id == 'm' ? mathFolder : name, 0xffffffff);
    for (var number = 1; number <= count; number++) {
      final note = Note(
        id: '$id-$number',
        folderId: id,
        title: '$name $number',
        createdAt: date,
        updatedAt: date.subtract(Duration(days: number)),
      );
      notes.notes[note.id] = note;
    }
  }

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        notesPort.overrideWithValue(notes),
        identityPort.overrideWithValue(IdentityStub()),
        profileVaultPort.overrideWithValue(MemoryProfiles()),
        speechPort.overrideWithValue(_Speech()),
      ],
      child: MaterialApp(
        theme: appTheme(Brightness.light),
        locale: Locale(language),
        supportedLocales: const [Locale('es'), Locale('en')],
        localizationsDelegates: const [
          ...GlobalMaterialLocalizations.delegates,
          q.FlutterQuillLocalizations.delegate,
        ],
        home: const LibraryPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Finder _folderNote(String title, {required bool grid}) => find.ancestor(
  of: find.text(title),
  matching: find.byWidgetPredicate(
    (widget) => grid ? widget is TextButton : widget is OutlinedButton,
  ),
);

void main() {
  for (final grid in [false, true]) {
    final view = grid ? 'cuadrícula' : 'lista';
    testWidgets('despliega una sola carpeta en $view y conserva la búsqueda', (
      tester,
    ) async {
      await _openLibrary(tester);
      if (grid) await _tap(tester, find.byTooltip('Vista de cuadrícula'));

      final preview = grid ? 2 : 6;
      final more = find.text(grid ? '+5 más' : 'Ver 7 apuntes');
      final firstVisible = _folderNote('Matemáticas $preview', grid: grid);
      final firstHidden = _folderNote('Matemáticas ${preview + 1}', grid: grid);
      final last = _folderNote('Matemáticas 7', grid: grid);
      final other = _folderNote('Física ${preview + 1}', grid: grid);
      final less = find.text('Mostrar menos');
      expect(firstVisible, findsOneWidget);
      expect(firstHidden, findsNothing);
      expect(other, findsNothing);
      expect(
        tester.getCenter(more).dy,
        greaterThan(tester.getCenter(firstVisible).dy),
      );

      await _tap(tester, more);
      expect(find.byType(SearchPage), findsNothing);
      expect(firstHidden, findsOneWidget);
      expect(last, findsOneWidget);
      expect(other, findsNothing);
      expect(tester.getCenter(less).dy, greaterThan(tester.getCenter(last).dy));

      await _tap(tester, last);
      expect(tester.widget<NotePage>(find.byType(NotePage)).note.id, 'm-7');
      await _tap(tester, find.byTooltip('Volver'));
      expect(last, findsOneWidget);

      await _tap(tester, less);
      expect(firstVisible, findsOneWidget);
      expect(firstHidden, findsNothing);
      expect(other, findsNothing);
      expect(
        tester.getCenter(more).dy,
        greaterThan(tester.getCenter(firstVisible).dy),
      );

      final search = find.text(grid ? 'Abrir' : 'Buscar en carpeta').first;
      await _tap(tester, search);
      expect(tester.widget<SearchPage>(find.byType(SearchPage)).folderId, 'm');
      expect(find.text('Buscar en Matemáticas'), findsOneWidget);
      final results = tester.widgetList<NoteTile>(find.byType(NoteTile));
      expect(results, isNotEmpty);
      expect(results.map((tile) => tile.note.folderId).toSet(), {'m'});
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'la búsqueda permite consultar nombres largos en una pantalla estrecha',
    (tester) async {
      const folder =
          'Matemáticas aplicadas a ingeniería, investigación y análisis de datos avanzados';
      await _openLibrary(
        tester,
        mathFolder: folder,
        language: 'en',
        size: const Size(320, 900),
      );
      await _tap(tester, find.text('Search in folder').first);

      const label = 'Search in $folder';
      final labelText = find.text(label);
      final paragraph = tester.renderObject<RenderParagraph>(labelText);
      expect(paragraph.overflow, TextOverflow.ellipsis);
      expect(paragraph.didExceedMaxLines, isTrue);

      final field = find.byKey(const Key('search-field'));
      await tester.longPress(find.byTooltip(label));
      await tester.pumpAndSettle();
      expect(find.text(label, findRichText: true), findsNWidgets(2));
      await tester.tap(field);
      await tester.enterText(field, 'Matemáticas 7');
      await tester.pumpAndSettle();
      expect(labelText, findsOneWidget);
      expect(tester.widget<NoteTile>(find.byType(NoteTile)).note.id, 'm-7');
      expect(tester.takeException(), isNull);

      Navigator.of(tester.element(field)).pop();
      await tester.pumpAndSettle();
      await _tap(tester, find.byTooltip('Search'));
      expect(
        tester.widget<TextField>(field).decoration!.hintText,
        'Search your notes',
      );
      expect(find.byTooltip(label), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
