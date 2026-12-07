import 'package:draft_ai/core/presentation/design.dart';
import 'package:draft_ai/features/export/presentation/export_preview_page.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/domain/ports.dart';
import 'package:draft_ai/features/notes/domain/use_cases.dart';
import 'package:draft_ai/features/notes/presentation/controller.dart';
import 'package:draft_ai/features/notes/presentation/library_page.dart';
import 'package:draft_ai/features/notes/presentation/note_page.dart';
import 'package:draft_ai/features/settings/presentation/settings_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart' as q;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ai_adapter_test.dart' show IdentityStub;
import 'support/memory_notes.dart';

class _StubAi extends Fake implements AiService {
  @override
  bool get configured => false;
}

class _StubExport extends Fake implements ExportService {
  @override
  Future<void> export(List<Note> notes, ExportFormat format) async {}
}

class _StubSpeech extends Fake implements SpeechService {
  @override
  Future<bool> listen(void Function(String) onResult) async => false;

  @override
  Future<void> stop() async {}
}

Widget _app({required MemoryNotes repo, required Widget home}) => ProviderScope(
  overrides: [
    notesPort.overrideWithValue(repo),
    aiPort.overrideWithValue(_StubAi()),
    exportPort.overrideWithValue(_StubExport()),
    speechPort.overrideWithValue(_StubSpeech()),
    identityPort.overrideWithValue(IdentityStub()),
    profileVaultPort.overrideWithValue(MemoryProfiles()),
    actionsPort.overrideWithValue(
      NoteActions(repo, () => DateTime(2026, 11, 20), () => 'new-id'),
    ),
  ],
  child: MaterialApp(
    theme: appTheme(Brightness.light),
    locale: const Locale('es'),
    supportedLocales: const [Locale('es'), Locale('en')],
    localizationsDelegates: const [
      ...GlobalMaterialLocalizations.delegates,
      q.FlutterQuillLocalizations.delegate,
    ],
    home: home,
  ),
);

void _configureView(WidgetTester tester) {
  tester.view.physicalSize = const Size(520, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Note _sampleNote({required String id, required String title}) {
  final now = DateTime(2026, 11, 20);
  return Note(
    id: id,
    folderId: 'f1',
    title: title,
    plainText: 'Contenido de prueba',
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  testWidgets(
    'El menú de acciones de un apunte activo ejecuta editar, buscar, exportar, IA y papelera',
    (tester) async {
      _configureView(tester);
      final repo = MemoryNotes()
        ..folders['f1'] = const Folder('f1', 'Carpeta', 0xff88aabb)
        ..notes['n1'] = _sampleNote(id: 'n1', title: 'Apunte menú');
      addTearDown(repo.close);

      await tester.pumpWidget(_app(repo: repo, home: const LibraryPage()));
      await tester.pumpAndSettle();

      Future<void> openMenuAndTap(String label) async {
        await tester.tap(find.byTooltip('Acciones del apunte').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      Future<void> popTop() async {
        final context = tester.element(find.byType(Scaffold).last);
        Navigator.of(context).pop();
        await tester.pumpAndSettle();
      }

      await openMenuAndTap('Renombrar apunte');
      expect(find.byType(NotePage), findsOneWidget);
      await popTop();

      await openMenuAndTap('Buscar');
      expect(find.byType(SearchPage), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('search-field')),
        'zzzz_sin_coincidencias',
      );
      await tester.pumpAndSettle();
      expect(
        find.text('No se encontraron apuntes. Prueba otra palabra.'),
        findsOneWidget,
      );
      await popTop();

      await openMenuAndTap('Exportar');
      expect(find.text('Exportar como:'), findsOneWidget);
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();

      await openMenuAndTap('Generar resumen');
      expect(find.text('MOTOR CONTEXTUAL'), findsOneWidget);
      await popTop();

      await openMenuAndTap('Enviar a la papelera');
      expect(repo.notes['n1']!.deletedAt, isNotNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('NotePage envía el apunte a la papelera y regresa', (
    tester,
  ) async {
    _configureView(tester);
    final note = _sampleNote(id: 'n1', title: 'Apunte directo');
    final repo = MemoryNotes()
      ..folders['f1'] = const Folder('f1', 'Carpeta', 0xff88aabb)
      ..notes[note.id] = note;
    addTearDown(repo.close);

    await tester.pumpWidget(
      _app(
        repo: repo,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openPage(context, NotePage(note: note)),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Enviar a la papelera'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();

    expect(repo.notes['n1']!.deletedAt, isNotNull);
    expect(find.text('Abrir'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AboutPage abre InformationPage desde Centro de ayuda', (
    tester,
  ) async {
    _configureView(tester);
    final repo = MemoryNotes();
    addTearDown(repo.close);

    await tester.pumpWidget(_app(repo: repo, home: const AboutPage()));
    await tester.pumpAndSettle();

    expect(find.text('Acerca de DraftAI'), findsOneWidget);
    expect(find.text('TUS IDEAS, SIEMPRE A MANO'), findsOneWidget);

    await tester.tap(find.text('Centro de ayuda'));
    await tester.pumpAndSettle();
    expect(find.byType(InformationPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ExportPreviewPage muestra la sección Personalizar documento', (
    tester,
  ) async {
    _configureView(tester);
    final note = _sampleNote(id: 'n1', title: 'Apunte export');
    final repo = MemoryNotes()
      ..folders['f1'] = const Folder('f1', 'Carpeta', 0xff88aabb)
      ..notes[note.id] = note;
    addTearDown(repo.close);

    await tester.pumpWidget(
      _app(
        repo: repo,
        home: ExportPreviewPage(notes: [note], format: ExportFormat.pdf),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Personalizar documento'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Personalizar documento'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
