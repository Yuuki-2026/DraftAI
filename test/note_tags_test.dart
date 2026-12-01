import 'package:draft_ai/core/presentation/design.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/domain/use_cases.dart';
import 'package:draft_ai/features/notes/presentation/controller.dart';
import 'package:draft_ai/features/notes/presentation/library_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart' as q;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ai_adapter_test.dart' show IdentityStub;
import 'support/memory_notes.dart';

Future<MemoryNotes> _openLibrary(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 920);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final date = DateTime(2026, 11, 29);
  const first = Folder('f', 'Matemáticas', 0xffffffff);
  const second = Folder('g', 'Física', 0xffffffff);
  final notes = MemoryNotes()
    ..folders[first.id] = first
    ..folders[second.id] = second;
  addTearDown(notes.close);

  Note note(String id, String folder, String title, int days) => Note(
    id: id,
    folderId: folder,
    title: title,
    createdAt: date,
    updatedAt: date.subtract(Duration(days: days)),
  );

  notes.notes['new'] = note('new', first.id, 'Apunte actual', 0);
  notes.notes['old'] = note(
    'old',
    second.id,
    'Apunte antiguo',
    90,
  ).copyWith(tags: ['EXAMEN']);
  notes.notes['deleted'] = note(
    'deleted',
    second.id,
    'Apunte eliminado',
    1,
  ).copyWith(tags: ['Eliminado'], deletedAt: date);
  for (var index = 1; index <= 8; index++) {
    notes.notes['other-$index'] = note(
      'other-$index',
      second.id,
      'Otro apunte $index',
      index,
    );
  }

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        notesPort.overrideWithValue(notes),
        identityPort.overrideWithValue(IdentityStub()),
        profileVaultPort.overrideWithValue(MemoryProfiles()),
        actionsPort.overrideWithValue(
          NoteActions(notes, () => date, () => 'id'),
        ),
      ],
      child: MaterialApp(
        theme: appTheme(Brightness.light),
        locale: const Locale('es'),
        supportedLocales: const [Locale('es')],
        localizationsDelegates: const [
          ...GlobalMaterialLocalizations.delegates,
          q.FlutterQuillLocalizations.delegate,
        ],
        home: const LibraryPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return notes;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'guarda etiquetas y filtra apuntes de cualquier carpeta en Inicio',
    (tester) async {
      final notes = await _openLibrary(tester);
      Future<void> tap(String text) => _tap(tester, find.text(text));
      final add = find.widgetWithText(ActionChip, 'Añadir etiqueta');
      final confirm = find.widgetWithText(FilledButton, 'Añadir');
      final back = find.byTooltip('Volver');

      await _tap(tester, find.text('Apunte actual').first);
      await tap('Editar');
      await _tap(tester, add);
      await tester.enterText(find.byType(TextFormField), '  #Examen  ');
      await _tap(tester, confirm);
      expect(notes.notes['new']!.tags, isEmpty);

      await _tap(tester, add);
      await tester.enterText(find.byType(TextFormField), 'EXAMEN');
      await _tap(tester, confirm);
      expect(find.text('Esa etiqueta ya está en el apunte.'), findsOneWidget);
      await tap('Cancelar');
      await tap('Guardar');
      expect(notes.notes['new']!.tags, ['Examen']);
      await _tap(tester, back);

      expect(find.widgetWithText(ChoiceChip, '#Eliminado'), findsNothing);
      await _tap(tester, find.widgetWithText(ChoiceChip, '#Examen'));
      expect(
        tester
            .widgetList<NoteTile>(find.byType(NoteTile))
            .map((tile) => tile.note.id),
        ['new', 'old'],
      );
      expect(find.text('Recientes'), findsNothing);

      await tap('Apunte actual');
      await tap('Editar');
      await _tap(tester, find.byTooltip('Quitar etiqueta'));
      await _tap(tester, back);
      await tap('Descartar');
      expect(notes.notes['new']!.tags, ['Examen']);
      await _tap(tester, back);
      expect(find.text('Apunte antiguo'), findsOneWidget);

      await tap('Apunte actual');
      await tap('Editar');
      await _tap(tester, find.byTooltip('Quitar etiqueta'));
      await tap('Guardar');
      await _tap(tester, back);
      expect(notes.notes['new']!.tags, isEmpty);
      expect(find.text('Apunte actual'), findsNothing);

      await tap('Todas las etiquetas');
      expect(find.text('Recientes'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
