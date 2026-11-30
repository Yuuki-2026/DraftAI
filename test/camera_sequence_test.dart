import 'dart:convert';

import 'package:draft_ai/core/presentation/design.dart';
import 'package:draft_ai/features/capture/presentation/capture_page.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/domain/note_document.dart';
import 'package:draft_ai/features/notes/domain/ports.dart';
import 'package:draft_ai/features/notes/domain/use_cases.dart';
import 'package:draft_ai/features/notes/presentation/controller.dart';
import 'package:draft_ai/features/notes/presentation/note_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Uint8List;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart' as q;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ai_adapter_test.dart' show IdentityStub;
import 'support/memory_notes.dart';

final _photoBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAACgAAAAYCAIAAAAH5iiXAAAAKElEQVR4nGMIKJgwIIhh1OJRi0ctHrV41OJRi4ePxQBOHew9RmApdgAAAABJRU5ErkJggg==',
);

class _Camera extends Fake implements MediaRepository {
  final requests = <CaptureSource>[];
  int shots = 0;

  @override
  Future<List<PickedFile>> pick(CaptureSource source) async {
    requests.add(source);
    if (source != CaptureSource.camera || shots == 2) return [];
    shots++;
    return [PickedFile('foto-$shots.png', 'image/png', _photoBytes)];
  }

  @override
  Future<Attachment> store(PickedFile file) async =>
      Attachment(file.name, file.name, file.mime);

  @override
  Future<Uint8List> read(Attachment attachment) async => _photoBytes;
}

Future<MemoryNotes> _open(
  WidgetTester tester,
  _Camera camera, {
  required bool noteEditor,
}) async {
  tester.view.physicalSize = const Size(400, 980);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final date = DateTime.utc(2026, 11, 29);
  final note = Note(
    id: 'n',
    folderId: 'f',
    title: 'Apunte',
    plainText: 'Antes después',
    createdAt: date,
    updatedAt: date,
  );
  final notes = MemoryNotes()
    ..folders['f'] = const Folder('f', 'Clases', 0xffffffff)
    ..notes['n'] = note;
  addTearDown(notes.close);
  String newId() => 'test-id';
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        notesPort.overrideWithValue(notes),
        mediaPort.overrideWithValue(camera),
        identityPort.overrideWithValue(IdentityStub()),
        profileVaultPort.overrideWithValue(MemoryProfiles()),
        idPort.overrideWithValue(newId),
        actionsPort.overrideWithValue(NoteActions(notes, DateTime.now, newId)),
      ],
      child: MaterialApp(
        theme: appTheme(Brightness.light),
        locale: const Locale('es'),
        supportedLocales: const [Locale('es')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          q.FlutterQuillLocalizations.delegate,
        ],
        home: noteEditor
            ? NotePage(note: note, edit: true)
            : const CapturePage(source: CaptureSource.camera),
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
  testWidgets('la cámara suma fotos a la vista previa del mismo lote', (
    tester,
  ) async {
    final camera = _Camera();
    await _open(tester, camera, noteEditor: false);
    expect(find.text('1 elemento'), findsOneWidget);

    final scrollable = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;
    final another = find.text('Tomar otra foto');
    final batchCount = find.text('2 elementos');
    for (var i = 0; i < 2; i++) {
      await tester.scrollUntilVisible(another, 220, scrollable: scrollable);
      await _tap(tester, another);
      await tester.scrollUntilVisible(batchCount, -220, scrollable: scrollable);
      expect(batchCount, findsOneWidget);
    }
    await tester.scrollUntilVisible(
      find.text('Añadir de la galería'),
      220,
      scrollable: scrollable,
    );

    await _tap(tester, find.text('Añadir de la galería'));
    expect(camera.requests, [
      CaptureSource.camera,
      CaptureSource.camera,
      CaptureSource.camera,
      CaptureSource.gallery,
    ]);
    expect(find.text('Hazlo tú'), findsOneWidget);
  });

  testWidgets(
    'el editor conserva las fotos y las inserta en el apunte al confirmar',
    (tester) async {
      final camera = _Camera();
      final notes = await _open(tester, camera, noteEditor: true);
      final editor = tester
          .widget<q.QuillEditor>(find.byType(q.QuillEditor))
          .controller;
      editor.updateSelection(
        const TextSelection.collapsed(offset: 6),
        q.ChangeSource.local,
      );

      await _tap(tester, find.byTooltip('Insertar'));
      await _tap(tester, find.text('Tomar una fotografía para el apunte'));
      expect(find.text('1 foto'), findsOneWidget);

      final another = find.text('Tomar otra foto');
      await _tap(tester, another);
      expect(find.text('2 fotos'), findsOneWidget);
      await _tap(tester, another);
      expect(find.text('2 fotos'), findsOneWidget);
      expect(editor.document.toPlainText(), 'Antes después\n');

      final insert = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Insertar'),
      );
      await _tap(tester, insert);
      final delta = editor.document.toDelta().toJson();
      final photos = delta.where((op) => op['insert'] is Map).toList();
      expect(
        photos.map(
          (op) => NoteDocument.mediaId(op['insert'][NoteDocument.mediaKey]),
        ),
        ['foto-1.png', 'foto-2.png'],
      );
      expect(delta.first['insert'], startsWith('Antes'));
      expect(delta.last['insert'], contains('después'));
      expect(notes.notes['n']!.attachments, isEmpty);
      expect(camera.requests, List.filled(3, CaptureSource.camera));

      await _tap(tester, find.text('Guardar'));
      expect(notes.notes['n']!.attachments.map((a) => a.name), [
        'foto-1.png',
        'foto-2.png',
      ]);
    },
  );
}
