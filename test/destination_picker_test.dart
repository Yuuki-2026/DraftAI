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
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final date = DateTime.utc(2026, 11, 29);
  final repo = MemoryNotes()
    ..folders['physics'] = const Folder('physics', 'Física', 0xffffffff)
    ..folders['math'] = const Folder('math', 'Matemáticas', 0xffffffff)
    ..folders['empty'] = const Folder('empty', 'Carpeta vacía', 0xffffffff)
    ..notes['motion'] = Note(
      id: 'motion',
      folderId: 'physics',
      title: 'Movimiento',
      createdAt: date,
      updatedAt: date,
    )
    ..notes['energy'] = Note(
      id: 'energy',
      folderId: 'physics',
      title: 'Energía',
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
        theme: appTheme(brightness),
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
  for (final brightness in Brightness.values) {
    testWidgets('resalta el apunte seleccionado en tema ${brightness.name}', (
      tester,
    ) async {
      await _openPicker(
        tester,
        count: 1,
        onComplete: (_) async {},
        brightness: brightness,
      );
      final colors = appTheme(brightness).colorScheme;
      Finder material(String title) => find
          .ancestor(of: find.text(title), matching: find.byType(Material))
          .first;
      ListTile tile(String title) =>
          tester.widget<ListTile>(find.widgetWithText(ListTile, title));
      Color? colorOf(String title) =>
          tester.widget<Material>(material(title)).color;

      await _tap(tester, 'Física');
      expect(colorOf('Física'), colors.surfaceContainerHigh);
      await _tap(tester, 'Continuar al paso 2');

      for (final (chosen, other) in [
        ('Movimiento', 'Energía'),
        ('Energía', 'Movimiento'),
      ]) {
        await _tap(tester, chosen);
        expect(tile(chosen).selected, isTrue);
        expect(colorOf(chosen), colors.surfaceContainerHighest);
        final badge = tile(chosen).trailing! as Container;
        expect((badge.decoration! as BoxDecoration).color, colors.primary);
        final check = badge.child! as Icon;
        expect(check.icon, Icons.check);
        expect(check.color, colors.onPrimary);

        expect(tile(other).selected, isFalse);
        expect(colorOf(other), colors.surfaceContainerLow);
        expect((tile(other).trailing! as Icon).icon, Icons.circle);
      }
    });
  }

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

  testWidgets('distingue búsqueda sin coincidencias y carpeta vacía', (
    tester,
  ) async {
    await _openPicker(tester, count: 1, onComplete: (_) async {});
    await _tap(tester, 'Física');
    await _tap(tester, 'Continuar al paso 2');

    final search = find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.hintText == 'Buscar apunte',
    );
    await tester.enterText(search, 'Tema inexistente');
    await tester.pumpAndSettle();
    expect(
      find.text('No hay apuntes que coincidan con la búsqueda.'),
      findsOneWidget,
    );
    await tester.enterText(search, '');
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    await _tap(tester, 'Carpeta vacía');
    await _tap(tester, 'Continuar al paso 2');

    expect(find.text('Esta carpeta aún no tiene apuntes.'), findsOneWidget);
    expect(
      find.text('No hay apuntes que coincidan con la búsqueda.'),
      findsNothing,
    );
  });

  testWidgets(
    'la revisión distingue un título coincidente de un apunte nuevo',
    (tester) async {
      await _openPicker(tester, count: 1, onComplete: (_) async {});
      await tester.scrollUntilVisible(
        find.text('Agregar nueva carpeta'),
        180,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await _tap(tester, 'Agregar nueva carpeta');
      await tester.enterText(find.byKey(const ValueKey('folder-0')), 'física ');
      await _tap(tester, 'Continuar al paso 2');

      final title = find.byKey(const ValueKey('title-0'));
      final create = find.ancestor(
        of: find.text('Crear un apunte nuevo'),
        matching: find.byWidgetPredicate((widget) => widget is OutlinedButton),
      );
      expect(
        tester.getTopLeft(title).dy - tester.getBottomLeft(create).dy,
        greaterThanOrEqualTo(12),
      );
      await tester.enterText(title, 'movimiento');
      await _tap(tester, 'Continuar al paso 3');
      expect(
        find.text('Al guardar, el contenido se añadirá al apunte existente.'),
        findsOneWidget,
      );
      expect(find.text('Movimiento'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      await tester.enterText(title, 'Laboratorio');
      await _tap(tester, 'Continuar al paso 3');
      expect(
        find.text('Al guardar, se creará el apunte indicado.'),
        findsOneWidget,
      );
      expect(find.text('Laboratorio'), findsOneWidget);
    },
  );
}
