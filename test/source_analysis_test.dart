import 'dart:convert';
import 'dart:typed_data';

import 'package:draft_ai/features/ai/data/direct_ai.dart';
import 'package:draft_ai/features/capture/presentation/source_review.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/domain/note_document.dart';
import 'package:draft_ai/features/notes/domain/ports.dart';
import 'package:draft_ai/features/notes/domain/use_cases.dart';
import 'package:draft_ai/features/notes/presentation/controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'ai_adapter_test.dart' show IdentityStub;
import 'support/memory_notes.dart';

PickedFile _textFile(String name) =>
    PickedFile(name, 'text/plain', Uint8List.fromList(utf8.encode(name)));

DirectAi _provider(List<Map<String, Object?>> Function() items) {
  final client = MockClient(
    (_) async => http.Response(
      jsonEncode({
        'model': 'gpt-6-luna',
        'choices': [
          {
            'message': {
              'content': jsonEncode({'items': items()}),
            },
          },
        ],
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    ),
  );
  addTearDown(client.close);
  return DirectAi(
    endpoint: Uri.parse('https://api.openai.com/v1/'),
    apiKey: 'simulada',
    model: 'gpt-6-luna',
    provider: AiProvider.openAi,
    client: client,
  );
}

AnalysisProposal _proposal(
  int index, {
  List<AnalysisProposal> items = const [],
}) => AnalysisProposal(
  text: '',
  summary: '',
  title: '',
  topic: '',
  folderName: '',
  sourceIndex: index,
  items: items,
);

class _SourceMedia extends Fake implements MediaRepository {
  @override
  Future<Attachment> store(PickedFile file) async =>
      Attachment(file.name.replaceAll('.', '_'), file.name, file.mime);

  @override
  Future<Uint8List> read(Attachment attachment) async => base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAACgAAAAYCAIAAAAH5iiXAAAAKElEQVR4nGMIKJgwIIhh1OJRi0ctHrV41OJRi4ePxQBOHew9RmApdgAAAABJRU5ErkJggg==',
  );
}

void main() {
  testWidgets(
    'Guarda el contenido al lado de cada adjunto en el mismo apunte',
    (tester) async {
      tester.view.physicalSize = const Size(600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = MemoryNotes();
      addTearDown(repository.close);
      const folder = Folder('study', 'Sistemas Operativos', 0xffffffff);
      final note = Note(
        id: 'memory',
        folderId: folder.id,
        title: 'Unidad 3',
        createdAt: DateTime(2026, 11, 30),
        updatedAt: DateTime(2026, 11, 30),
        plainText: 'Contenido previo',
        summary: 'Resumen previo',
        summaryModel: 'modelo previo',
      );
      await repository.saveFolder(folder);
      await repository.save(note);
      final library = await repository.load();
      final media = _SourceMedia();
      final drafts = <SourceDraft>[];
      for (final (name, mime, explanation, partial) in [
        (
          'pizarra.png',
          'image/png',
          '**Paginación** divide la memoria.',
          false,
        ),
        (
          'clase.pdf',
          'application/pdf',
          'Los marcos alojan las páginas.',
          true,
        ),
      ]) {
        final bytes = await media.read(Attachment('fixture', name, mime));
        drafts.add(
          SourceDraft(
            PickedFile(name, mime, bytes),
            AnalysisProposal(
              text: '',
              summary: explanation,
              title: note.title,
              topic: 'Memoria',
              folderName: folder.name,
              folderId: folder.id,
              noteId: note.id,
              model: 'modelo de prueba',
              partial: partial,
            ),
            library,
          ),
        );
      }

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notesPort.overrideWithValue(repository),
            mediaPort.overrideWithValue(media),
            identityPort.overrideWithValue(IdentityStub()),
            profileVaultPort.overrideWithValue(MemoryProfiles()),
            actionsPort.overrideWithValue(
              NoteActions(repository, DateTime.now, () => 'generated'),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('es'),
            supportedLocales: const [Locale('es')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: SourceReviewPage(drafts: drafts),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continuar y organizar lote'));
      await tester.pumpAndSettle();

      final saved = (await repository.load()).active.single;
      expect(saved.summary, note.summary);
      expect(saved.summaryModel, note.summaryModel);
      expect(saved.attachments.map((a) => a.name), [
        'pizarra.png',
        'clase.pdf',
      ]);
      final ops = NoteDocument.delta(saved);
      final elements = ops.map((op) => op['insert']).toList();
      int attachment(String id) => elements.indexWhere(
        (e) => e is Map && NoteDocument.mediaId(e[NoteDocument.mediaKey]) == id,
      );
      final first = attachment('pizarra_png');
      final second = attachment('clase_pdf');
      final photoContent = elements.indexWhere(
        (e) => e is String && e.contains('Contenido · pizarra.png'),
      );
      final pdfContent = elements.indexWhere(
        (e) => e is String && e.contains('Contenido · clase.pdf'),
      );
      expect(photoContent, greaterThanOrEqualTo(0));
      expect(first, greaterThan(photoContent));
      expect(pdfContent, greaterThan(first));
      expect(second, greaterThan(pdfContent));
      expect(saved.plainText, contains('Paginación divide la memoria.'));
      expect(saved.plainText, contains('Los marcos alojan las páginas.'));
      expect(saved.plainText, contains('Generado por IA · modelo de prueba'));
      expect(saved.plainText, contains('Análisis parcial de la fuente'));
      expect(
        ops,
        contains(
          equals({
            'insert': 'Paginación',
            'attributes': {'bold': true},
          }),
        ),
      );
      expect(tester.takeException(), isNull);
    },
  );

  test('El lote rechaza índices de fuentes repetidos y fuera de rango', () {
    final files = [_textFile('a.txt'), _textFile('b.md')];
    for (final invalid in [0, 2, -1]) {
      expect(
        () => SourceDraft.forBatch(
          files,
          _proposal(0, items: [_proposal(0), _proposal(invalid)]),
          const Library([], [], []),
        ),
        throwsA(isA<AppFailure>()),
      );
    }
  });

  test(
    'El modelo requiere un índice entero y los indicadores explícitos',
    () async {
      Map<String, Object?> response = {'sourceIndex': '0'};
      final provider = _provider(() => [response]);
      final files = [_textFile('a.txt')];
      const library = Library([], [], []);
      await expectLater(
        provider.analyze(files, library),
        throwsA(isA<AppFailure>()),
      );
      response = {};
      await expectLater(
        provider.analyze(files, library),
        throwsA(isA<AppFailure>()),
      );
      response = {'sourceIndex': 0, 'academic': 'true'};
      final result = await provider.analyze(files, library);
      expect(result.items.single.academic, isFalse);
      expect(result.items.single.readable, isFalse);
    },
  );

  test(
    'Conserva la carpeta sin inventar un apunte ante una coincidencia ambigua',
    () {
      const folder = Folder('study', 'Sistemas Operativos', 0xffffffff);
      final date = DateTime(2026, 11, 30);
      final note = Note(
        id: 'memory',
        folderId: folder.id,
        title: 'Unidad 3',
        topic: 'Memoria virtual',
        createdAt: date,
        updatedAt: date,
      );
      final library = Library([folder], [], [note, note.copyWith(id: 'other')]);
      final file = _textFile('uno.txt');
      const ambiguous = AnalysisProposal(
        text: 'Paginación',
        summary: 'La memoria se divide en páginas.',
        title: 'Memoria virtual',
        topic: 'Paginación',
        folderName: 'Sistemas Operativos',
        noteTitle: 'Unidad 3',
      );
      final draft = SourceDraft(file, ambiguous, library);
      expect(draft.folderId, folder.id);
      expect(draft.noteId, isNull);
      expect(draft.noteTitle, isEmpty);
      expect(draft.include, isFalse);

      final matched = SourceDraft(
        file,
        ambiguous,
        Library([folder], [], [note]),
      );
      expect(matched.noteId, note.id);
      expect(matched.include, isTrue);
    },
  );

  testWidgets('El análisis respeta los índices y exige un destino válido', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = MemoryNotes();
    addTearDown(repository.close);
    const study = Folder('academic', 'Sistemas Operativos', 0xffffffff);
    const personal = Folder('personal', 'Personal', 0xffffffff);
    final date = DateTime(2026, 11, 30);
    final note = Note(
      id: 'personal-note',
      folderId: personal.id,
      title: 'Apunte privado',
      createdAt: date,
      updatedAt: date,
    );
    await repository.saveFolder(study);
    await repository.saveFolder(personal);
    await repository.save(note);
    final library = await repository.load();
    final files = [_textFile('apunte.md'), _textFile('lista.txt')];
    final provider = _provider(
      () => [
        {
          'sourceIndex': 1,
          'academic': false,
          'readable': true,
          'title': 'Lista personal',
          'summary': 'Resumen de lista',
          'folderId': personal.id,
          'noteId': note.id,
        },
        {
          'sourceIndex': 0,
          'academic': true,
          'readable': true,
          'title': 'Contenido de clase',
          'summary': 'Resumen académico',
          'folderId': study.id,
          'noteId': note.id,
        },
      ],
    );
    List<SourceDraft>? drafts;

    Widget screen(Widget child) => ProviderScope(
      overrides: [
        aiPort.overrideWithValue(provider),
        notesPort.overrideWithValue(repository),
      ],
      child: MaterialApp(
        locale: const Locale('es'),
        supportedLocales: const [Locale('es')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: child,
      ),
    );
    await tester.pumpWidget(
      screen(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  drafts = await Navigator.of(context).push<List<SourceDraft>>(
                    MaterialPageRoute(
                      builder: (_) =>
                          SourceAnalysisPage(groups: [files], library: library),
                    ),
                  ),
              child: const Text('Analizar'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Analizar'));
    await tester.pumpAndSettle();
    expect(drafts, hasLength(2));
    final academic = drafts![0], nonacademic = drafts![1];
    expect(academic.file.name, 'apunte.md');
    expect(academic.summary, 'Resumen académico');
    expect(academic.folderId, study.id);
    expect(academic.noteId, isNull);
    expect(academic.hasDestination, isFalse);
    expect(nonacademic.file.name, 'lista.txt');
    expect(nonacademic.summary, isEmpty);
    expect(nonacademic.folderId, isNull);
    expect(nonacademic.noteId, isNull);
    expect(nonacademic.include, isFalse);

    await tester.pumpWidget(screen(SourceReviewPage(drafts: drafts!)));
    await tester.pumpAndSettle();
    expect(find.text('Sin destino sugerido'), findsOneWidget);
    expect(find.text(study.name), findsOneWidget);
    expect(find.text('Elige un apunte'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuar y organizar lote'));
    await tester.pumpAndSettle();
    expect(
      find.text('Elige un destino para cada fuente seleccionada.'),
      findsOneWidget,
    );
    expect((await repository.load()).notes, [note]);
    expect(tester.takeException(), isNull);
  });
}
