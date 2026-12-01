import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_quill/flutter_quill.dart' as q;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:draft_ai/core/presentation/design.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/domain/ports.dart';
import 'package:draft_ai/features/notes/domain/note_sections.dart';
import 'package:draft_ai/features/notes/domain/use_cases.dart';
import 'package:draft_ai/features/notes/presentation/controller.dart';
import 'package:draft_ai/features/notes/presentation/note_page.dart';
import 'package:draft_ai/features/notes/presentation/note_reader.dart';

import 'ai_adapter_test.dart' show IdentityStub;
import 'support/memory_notes.dart';

final _originalDate = DateTime(2026, 10, 15);
final _editDate = DateTime(2026, 11, 28, 12);
const _noteTitle = 'Sistemas operativos';

Future<MemoryNotes> openEditor(
  WidgetTester tester, {
  bool edit = true,
  String text = 'Base',
  String document = '',
  AiService? ai,
}) async {
  tester.view.physicalSize = const Size(500, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final repo = MemoryNotes();
  repo.folders['f'] = const Folder('f', 'Clases', 0xFFFFFFFF);
  final note = Note(
    id: 'n',
    folderId: 'f',
    title: _noteTitle,
    plainText: text,
    document: document,
    createdAt: _originalDate,
    updatedAt: _originalDate,
  );
  repo.notes['n'] = note;
  addTearDown(repo.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        notesPort.overrideWithValue(repo),
        if (ai != null) aiPort.overrideWithValue(ai),
        identityPort.overrideWithValue(IdentityStub()),
        profileVaultPort.overrideWithValue(MemoryProfiles()),
        actionsPort.overrideWithValue(
          NoteActions(repo, () => _editDate, () => 'new'),
        ),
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
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(c).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      NotePage(note: repo.notes[note.id]!, edit: edit),
                ),
              ),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Abrir'));
  await tester.pumpAndSettle();
  return repo;
}

class _ImproveAi extends Fake implements AiService {
  String received = '';

  @override
  bool get configured => true;

  @override
  Future<String> transform(String text, AiAction action) async {
    expect(action, AiAction.improve);
    received = text;
    return r'**capital** y \(a*b*c\)';
  }
}

void main() {
  testWidgets('Mejorar conserva el formato en línea dentro de la selección', (
    tester,
  ) async {
    const original = 'Prefijo texto del apunte sufijo';
    const selected = 'texto del apunte';
    const replacement = r'capital y \(a*b*c\)';
    final ai = _ImproveAi();
    final repo = await openEditor(tester, text: original, ai: ai);
    final editor = tester
        .widget<q.QuillEditor>(find.byType(q.QuillEditor))
        .controller;
    final start = original.indexOf(selected);
    editor.updateSelection(
      TextSelection(baseOffset: start, extentOffset: start + selected.length),
      q.ChangeSource.local,
    );
    await tester.pump();
    await tester.tap(find.text('Mejorar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(ai.received, selected);
    await tester.tap(find.text('Mantener'));
    await tester.pumpAndSettle();

    expect(editor.document.toPlainText(), 'Prefijo $replacement sufijo\n');
    expect(editor.selection.baseOffset, start + replacement.length);
    expect(
      editor.document.toDelta().toJson(),
      contains(
        equals({
          'insert': 'capital',
          'attributes': {'bold': true},
        }),
      ),
    );
    expect(repo.notes['n']!.plainText, original);
    await tester.tap(find.text('Guardar').first);
    await tester.pumpAndSettle();
    expect(repo.notes['n']!.plainText, contains(replacement));
    expect(repo.notes['n']!.document, contains('"bold":true'));
  });

  testWidgets(
    'pasting then typing keeps editor stable and does not autosave; discard prompts',
    (tester) async {
      final repo = await openEditor(tester);
      final widget = tester.widget<q.QuillEditor>(find.byType(q.QuillEditor));
      final editor = widget.controller;
      widget.focusNode.requestFocus();
      await tester.pump();
      editor.replaceText(
        4,
        0,
        ' pegado',
        const TextSelection.collapsed(offset: 11),
      );
      await tester.pump(const Duration(seconds: 3));
      expect(
        identical(
          tester.widget<q.QuillEditor>(find.byType(q.QuillEditor)).controller,
          editor,
        ),
        true,
      );
      expect(editor.document.toPlainText(), contains('Base pegado'));
      expect(tester.testTextInput.hasAnyClients, true);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'Base pegado seguido\n',
          selection: TextSelection.collapsed(offset: 19),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(editor.document.toPlainText(), contains('seguido'));
      expect(repo.notes['n']!.plainText, 'Base');
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();
      expect(find.text('¿Guardar los cambios?'), findsOneWidget);
      await tester.tap(find.text('Descartar'));
      await tester.pumpAndSettle();
      expect(find.byType(NoteReader), findsOneWidget);
      expect(find.text('Base', findRichText: true), findsOneWidget);
      expect(repo.notes['n']!.plainText, 'Base');
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();
      expect(find.text('Abrir'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );
  for (final keyboardVisible in [false, true]) {
    testWidgets(
      'undo and redo respect keyboard state (visible: $keyboardVisible)',
      (tester) async {
        final repo = await openEditor(tester);
        final widget = tester.widget<q.QuillEditor>(find.byType(q.QuillEditor));
        widget.focusNode.requestFocus();
        await tester.pumpAndSettle();
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'Base editado\n',
            selection: TextSelection.collapsed(offset: 12),
          ),
        );
        await tester.pumpAndSettle();
        expect(widget.controller.document.toPlainText(), 'Base editado\n');

        if (!keyboardVisible) {
          widget.focusNode.unfocus();
          tester.testTextInput.hide();
          await tester.pumpAndSettle();
        }
        expect(tester.testTextInput.isVisible, keyboardVisible);
        tester.testTextInput.log.clear();
        for (final (action, expected) in [
          ('Deshacer', 'Base\n'),
          ('Rehacer', 'Base editado\n'),
        ]) {
          await tester.tap(find.byTooltip(action));
          await tester.pumpAndSettle();
          expect(widget.controller.document.toPlainText(), expected);
          expect(widget.focusNode.hasFocus, keyboardVisible);
          expect(tester.testTextInput.isVisible, keyboardVisible);
        }
        expect(
          tester.testTextInput.log.map((call) => call.method),
          isNot(anyOf(contains('TextInput.hide'), contains('TextInput.show'))),
        );

        widget.focusNode.requestFocus();
        await tester.pumpAndSettle();
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'Base editado otra vez\n',
            selection: TextSelection.collapsed(offset: 21),
          ),
        );
        // Quill can defer its caret update when it requests the keyboard.
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        expect(
          widget.controller.document.toPlainText(),
          'Base editado otra vez\n',
        );
        expect(repo.notes['n']!.plainText, 'Base');
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
      },
    );
  }

  testWidgets('reading scrolls and changes text size without estimated pages', (
    tester,
  ) async {
    final text = List.generate(
      80,
      (index) => 'Párrafo $index. Contenido de prueba para el modo lectura.',
    ).join('\n');
    await openEditor(tester, edit: false, text: text);
    tester.view.physicalSize = const Size(500, 340);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Lectura'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Mostrar indicador de páginas'), findsNothing);

    final readerFinder = find.byType(NoteReader);
    final reader = tester.widget<NoteReader>(readerFinder);
    final scroll = tester
        .widget<ListView>(find.byType(ListView).first)
        .controller!;
    scroll.jumpTo(scroll.position.viewportDimension + 1);
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(0));
    expect(tester.widget<NoteReader>(readerFinder), same(reader));
    expect(find.textContaining('aprox.', skipOffstage: false), findsNothing);

    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    double textSize() =>
        MediaQuery.textScalerOf(tester.element(readerFinder)).scale(20);
    final baseline = textSize();
    await tester.tap(find.byTooltip('Ampliar texto'));
    await tester.pumpAndSettle();
    expect(textSize(), greaterThan(baseline));
    await tester.tap(find.byTooltip('Reducir texto'));
    await tester.pumpAndSettle();
    expect(textSize(), closeTo(baseline, .01));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Atrás en edición vuelve al apunte sin pedir guardar si no cambió',
    (tester) async {
      final repo = await openEditor(tester, edit: false);
      await tester.tap(find.text('Editar'));
      await tester.pumpAndSettle();
      expect(find.text('Editar apunte'), findsOneWidget);

      final back = find.byTooltip('Volver');
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(NoteReader), findsOneWidget);
      expect(find.text('Editar apunte'), findsNothing);
      expect(repo.notes['n']!.plainText, 'Base');

      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text('Abrir'), findsOneWidget);
    },
  );

  testWidgets(
    'Atrás en edición conserva el borrador al cancelar y vuelve al apunte al guardar',
    (tester) async {
      final repo = await openEditor(tester, edit: false);
      await tester.tap(find.text('Editar'));
      await tester.pumpAndSettle();
      final editor = tester
          .widget<q.QuillEditor>(find.byType(q.QuillEditor))
          .controller;
      editor.replaceText(
        4,
        0,
        ' editada',
        const TextSelection.collapsed(offset: 12),
      );
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('¿Guardar los cambios?'), findsOneWidget);
      await tester.tap(find.text('Seguir editando'));
      await tester.pumpAndSettle();
      expect(find.text('Editar apunte'), findsOneWidget);
      expect(editor.document.toPlainText(), contains('Base editada'));
      expect(repo.notes['n']!.plainText, 'Base');

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Guardar'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NoteReader), findsOneWidget);
      expect(find.text('Base editada', findRichText: true), findsOneWidget);
      expect(repo.notes['n']!.plainText, contains('Base editada'));
      expect(find.text('Editar apunte'), findsNothing);
    },
  );

  testWidgets('Atrás en edición limpia el error al descartar un título vacío', (
    tester,
  ) async {
    final repo = await openEditor(tester);
    final back = find.byTooltip('Volver');
    const titleError = 'Escribe un título para guardar el apunte.';
    final title = tester
        .widget<TextField>(find.byKey(const Key('note-title')))
        .controller!;
    title.clear();
    await tester.pumpAndSettle();
    expect(title.text, isEmpty);

    await tester.tap(back);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Guardar'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Editar apunte'), findsOneWidget);
    expect(find.text(titleError), findsOneWidget);

    await tester.tap(back);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Descartar'));
    await tester.pumpAndSettle();
    expect(find.byType(NoteReader), findsOneWidget);
    expect(repo.notes['n']!.title, _noteTitle);
    await tester.tap(find.text('Editar'));
    await tester.pumpAndSettle();
    expect(find.text(titleError), findsNothing);
  });

  testWidgets('Busca y recorre coincidencias solo dentro del apunte', (
    tester,
  ) async {
    await openEditor(
      tester,
      edit: false,
      document:
          '[{"insert":"Me","attributes":{"bold":true}},{"insert":"moria virtual.\\n"},'
          '{"insert":{"draftai-table":"{\\"rows\\":[[\\"Otra MEMORIA\\"]] }"}},'
          '{"insert":"\\nApuntes.\\n"}]',
    );
    await tester.tap(find.byTooltip('Buscar en este apunte'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'memoria');
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Coincidencia siguiente'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Coincidencia anterior'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Volver'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(NoteReader), findsOneWidget);
    await tester.tap(find.text('Más'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Encontrar texto clave'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ausente');
    await tester.pumpAndSettle();
    expect(find.text('0 / 0'), findsOneWidget);
    expect(find.byType(NoteReader), findsOneWidget);
  });

  testWidgets('save is explicit; back exits reading before leaving the note', (
    tester,
  ) async {
    final repo = await openEditor(tester);
    final editor = tester
        .widget<q.QuillEditor>(find.byType(q.QuillEditor))
        .controller;
    editor.replaceText(
      4,
      0,
      ' editado',
      const TextSelection.collapsed(offset: 12),
    );
    await tester.pump();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(repo.notes['n']!.plainText, contains('Base editado'));
    expect(find.text('Cambios guardados.'), findsOneWidget);
    await tester.tap(find.byTooltip('Lectura'));
    await tester.pumpAndSettle();
    expect(find.text('Modo lectura'), findsOneWidget);
    await tester.tap(find.byTooltip('Volver'));
    await tester.pumpAndSettle();
    expect(find.byType(NotePage), findsOneWidget);
    expect(find.text('Modo lectura'), findsNothing);
    expect(find.byTooltip('Lectura'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text(_noteTitle)),
      findsOneWidget,
    );
    expect(find.text('Base editado', findRichText: true), findsOneWidget);
    await tester.tap(find.byTooltip('Volver'));
    await tester.pumpAndSettle();
    expect(find.text('Abrir'), findsOneWidget);
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    final reopened = tester.widget<q.QuillEditor>(find.byType(q.QuillEditor));
    expect(
      reopened.controller.document.toPlainText(),
      contains('Base editado'),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
  testWidgets(
    'las plantillas editables y la vista previa caben con el teclado',
    (tester) async {
      final repo = await openEditor(tester);
      await tester.tap(find.byTooltip('Fórmula'));
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      final field = find.descendant(
        of: dialog,
        matching: find.byType(TextField),
      );
      final input = tester.widget<TextField>(field).controller!;
      for (final (label, source) in [
        ('Fracción', r'\frac{a}{b}'),
        ('Raíz', r'\sqrt{x}'),
        ('Potencia', r'x^{2}'),
        ('Fracción', r'\frac{a}{b}'),
      ]) {
        await tester.tap(find.widgetWithText(ActionChip, label));
        await tester.pumpAndSettle();
        expect(input.text, source);
        expect(input.selection.textInside(input.text), source);
      }
      final math = find.byType(Math);
      expect(tester.widget<Math>(math).textStyle?.fontSize, 22);
      expect(tester.widget<Math>(math).parseError, isNull);
      expect(repo.notes['n']!.plainText, 'Base');

      tester.view.physicalSize = const Size(340, 600);
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      const edited = r'\frac{3}{4}';
      await tester.enterText(field, List.filled(16, edited).join(' + '));
      await tester.pumpAndSettle();
      final horizontal = find.ancestor(
        of: math,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.right,
        ),
      );
      await tester.ensureVisible(horizontal);
      await tester.pumpAndSettle();
      final position = tester.state<ScrollableState>(horizontal).position;
      expect(position.maxScrollExtent, greaterThan(0));
      await tester.drag(horizontal, const Offset(-80, 0));
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(0));

      await tester.enterText(field, edited);
      await tester.pumpAndSettle();
      final insert = find.widgetWithText(FilledButton, 'Insertar');
      expect(insert.hitTestable(), findsOneWidget);
      await tester.tap(insert);
      tester.view.resetViewInsets();
      tester.view.physicalSize = const Size(500, 1100);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(repo.notes['n']!.plainText, contains(r'\(\frac{3}{4}\)'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('la fórmula de varias líneas se renderiza después de guardar', (
    tester,
  ) async {
    const tex =
        r'\frac{1}{2} +'
        '\n'
        r'x^2';
    const source =
        r'\('
        '$tex'
        r'\)';
    final repo = await openEditor(tester);
    final editor = tester
        .widget<q.QuillEditor>(find.byType(q.QuillEditor))
        .controller;
    editor.updateSelection(
      const TextSelection.collapsed(offset: 4),
      q.ChangeSource.local,
    );
    await tester.tap(find.byTooltip('Fórmula'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      tex,
    );
    await tester.pumpAndSettle();
    final preview = tester.widget<Math>(find.byType(Math));
    expect(preview.parseError, isNull);
    expect(preview.textStyle?.fontSize, 22);
    await tester.tap(find.text('Insertar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(repo.notes['n']!.plainText, contains('Base$source'));

    await tester.tap(find.byTooltip('Lectura'));
    await tester.pumpAndSettle();
    final rendered = tester.widget<Math>(find.byType(Math));
    expect(rendered.parseError, isNull);
    expect(rendered.textStyle?.fontSize, 18);
    expect(find.text('Base\uFFFC', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
  for (final fromInsert in [false, true]) {
    testWidgets(
      fromInsert
          ? 'Añadir tema desde Insertar guarda la sección y su fecha'
          : 'Añadir tema desde el apunte guarda la sección y su fecha',
      (tester) async {
        const newTopic = 'Gestión de señales';
        final repo = await openEditor(tester);
        if (fromInsert) {
          await tester.tap(find.byTooltip('Insertar'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Crear una sección al final del apunte'));
        } else {
          await tester.ensureVisible(find.text('Añadir tema'));
          await tester.tap(find.text('Añadir tema'));
        }
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, newTopic);
        await tester.tap(find.text('Añadir'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Guardar'));
        await tester.pumpAndSettle();
        final saved = repo.notes['n']!;
        expect(repo.notes.length, 1);
        final previousStamp = NoteSections.label(_originalDate);
        final newStamp = NoteSections.label(_editDate);
        expect(
          NoteSections.read(
            saved,
          ).map((section) => (section.title, NoteSections.label(section.date))),
          [(_noteTitle, previousStamp), (newTopic, newStamp)],
        );
        expect(saved.plainText, contains('$previousStamp\n$_noteTitle\nBase'));
        expect(saved.plainText, contains('$newStamp\n$newTopic'));

        Finder visibleText(String text) => find.descendant(
          of: find.byType(NoteReader),
          matching: find.text(text, findRichText: true),
        );
        final stamp = visibleText(newStamp);
        final heading = visibleText(newTopic);
        expect(stamp, findsOneWidget);
        expect(heading, findsOneWidget);
        expect(
          tester.getTopLeft(stamp).dy,
          lessThan(tester.getTopLeft(heading).dy),
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
      },
    );
  }
}
