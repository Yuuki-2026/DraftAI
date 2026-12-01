import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:draft_ai/core/security/secure_store.dart';
import 'package:draft_ai/features/capture/data/device_speech.dart';
import 'package:draft_ai/features/capture/data/local_media_repository.dart';
import 'package:draft_ai/features/notes/data/example_library.dart';
import 'package:draft_ai/features/notes/data/local/database.dart';
import 'package:draft_ai/features/notes/data/local_notes_repository.dart';
import 'package:draft_ai/features/notes/domain/note_sections.dart';
import 'package:draft_ai/features/notes/presentation/controller.dart';
import 'package:draft_ai/features/notes/presentation/library_page.dart';
import 'package:draft_ai/features/settings/presentation/example_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/ai_adapter_test.dart' show IdentityStub;
import 'app_test.dart' show waitUntil;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android carga ejemplos desde Perfil y encuentra sus temas', (
    tester,
  ) async {
    tester.testTextInput.register();
    addTearDown(tester.testTextInput.unregister);
    final root = await Directory.systemTemp.createTemp('draftai-samples-');
    addTearDown(() => root.delete(recursive: true));
    final database = AppDatabase.memory();
    addTearDown(database.close);
    final cipher = VaultCipher(await AesGcm.with256bits().newSecretKey());
    final notes = LocalNotesRepository(database, cipher);
    var nextId = 0;
    String id() => '${nextId++}';
    final media = LocalMediaRepository(root, root, cipher, id);
    final examples = ExampleLibrary(notes, media, id);
    final speech = DeviceSpeech();
    Widget screen(Widget page) => ProviderScope(
      overrides: [
        notesPort.overrideWithValue(notes),
        examplesPort.overrideWithValue(examples),
        identityPort.overrideWithValue(IdentityStub()),
        speechPort.overrideWithValue(speech),
      ],
      child: MaterialApp(
        locale: const Locale('es'),
        supportedLocales: const [Locale('es')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: page,
      ),
    );

    await tester.pumpWidget(screen(const ExamplePage()));
    await tester.pumpAndSettle();
    expect((await notes.load()).notes, isEmpty);
    await tester.tap(find.text('Cargar ejemplos'));
    await waitUntil(
      tester,
      () => find.text('15 ejemplos cargados').evaluate().isNotEmpty,
    );
    final library = await notes.load();
    expect(library.folders, hasLength(5));
    expect(library.notes, hasLength(15));
    final attachments = library.notes
        .expand((note) => note.attachments)
        .toList();
    expect(attachments, hasLength(4));
    for (final attachment in attachments) {
      expect(await media.read(attachment), isNotEmpty);
    }
    final processes = library.notes.singleWhere(
      (note) => note.topic == 'Gestión de procesos y concurrencia',
    );
    final date = DateTime(2026, 9, 22);
    final selected = NoteSections.select(processes, from: date, until: date);
    expect(selected?.plainText, contains('Semáforos POSIX'));
    expect(selected?.plainText, isNot(contains('Productor-consumidor')));

    await tester.pumpWidget(screen(const SearchPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tema'));
    await tester.enterText(find.byType(TextField), 'semaforos posix');
    await tester.pumpAndSettle();
    expect(find.text('Unidad 2'), findsOneWidget);
    expect(find.text('Unidad 1'), findsNothing);

    await tester.pumpWidget(screen(const ExamplePage()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar ejemplos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar'));
    await waitUntil(
      tester,
      () => find.text('15 ejemplos eliminados').evaluate().isNotEmpty,
    );
    expect((await notes.load()).notes, isEmpty);
    expect((await notes.load()).folders, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
