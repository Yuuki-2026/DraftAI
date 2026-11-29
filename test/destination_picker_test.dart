import 'dart:convert';
import 'dart:typed_data';

import 'package:draft_ai/core/presentation/design.dart';
import 'package:draft_ai/features/capture/presentation/destination_picker.dart';
import 'package:draft_ai/features/capture/presentation/source_draft.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/presentation/controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_notes.dart';

Future<void> _openPicker(
  WidgetTester tester, {
  required int count,
  required Future<void> Function(List<SourceDraft>) onComplete,
}) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final date = DateTime.utc(2026, 11, 29);
  final repo = MemoryNotes()
    ..folders['physics'] = const Folder('physics', 'Física', 0xffffffff)
    ..folders['math'] = const Folder('math', 'Matemáticas', 0xffffffff)
    ..notes['motion'] = Note(
      id: 'motion',
      folderId: 'physics',
      title: 'Movimiento',
      createdAt: date,
      updatedAt: date,
    )
    ..notes['algebra'] = Note(
      id: 'algebra',
      folderId: 'math',
      title: 'Álgebra',
      createdAt: date,
      updatedAt: date,
    );
  addTearDown(repo.close);
  final drafts = [
    for (var i = 1; i <= count; i++)
      SourceDraft.manual(
        PickedFile(
          'fuente-$i.txt',
          'text/plain',
          Uint8List.fromList(utf8.encode('Contenido $i')),
        ),
        repo.current,
      ),
  ];

  await tester.pumpWidget(
    ProviderScope(
      overrides: [notesPort.overrideWithValue(repo)],
      child: MaterialApp(
        theme: appTheme(Brightness.light),
        locale: const Locale('es'),
        supportedLocales: const [Locale('es')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: DestinationPicker(drafts: drafts, onComplete: onComplete),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String text) async {
  final item = find.text(text);
  await tester.ensureVisible(item);
  await tester.tap(item);
  await tester.pumpAndSettle();
}

Future<void> _chooseDestination(
  WidgetTester tester,
  String folder,
  String note,
) async {
  await _tap(tester, folder);
  await _tap(tester, 'Continuar al paso 2');
  await _tap(tester, note);
  await _tap(tester, 'Continuar al paso 3');
}

void main() {
  testWidgets('un destino común habilita Guardar lote sin repetir pasos', (
    tester,
  ) async {
    List<SourceDraft>? saved;
    await _openPicker(
      tester,
      count: 5,
      onComplete: (drafts) async {
        saved = drafts;
      },
    );

    await _chooseDestination(tester, 'Física', 'Movimiento');
    expect(find.text('Siguiente fuente'), findsOneWidget);
    await _tap(tester, 'Aplicar este destino a todo el lote');

    expect(saved, isNull);
    expect(find.text('Guardar lote'), findsOneWidget);
    expect(find.text('Siguiente fuente'), findsNothing);
    await _tap(tester, 'Guardar lote');

    expect(
      saved!.map((d) => (d.folderId, d.noteId)),
      List.filled(5, ('physics', 'motion')),
    );
    expect(saved!.map((d) => d.text), [
      for (var i = 1; i <= 5; i++) 'Contenido $i',
    ]);
  });

  testWidgets('cada fuente puede conservar un destino diferente', (
    tester,
  ) async {
    List<SourceDraft>? saved;
    await _openPicker(
      tester,
      count: 2,
      onComplete: (drafts) async {
        saved = drafts;
      },
    );

    await _chooseDestination(tester, 'Física', 'Movimiento');
    await _tap(tester, 'Siguiente fuente');
    expect(saved, isNull);
    await _chooseDestination(tester, 'Matemáticas', 'Álgebra');
    await _tap(tester, 'Guardar lote');

    expect(saved!.map((d) => (d.folderId, d.noteId)), [
      ('physics', 'motion'),
      ('math', 'algebra'),
    ]);
  });
}
