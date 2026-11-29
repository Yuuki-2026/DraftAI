import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_quill/flutter_quill.dart' as q;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:draft_ai/core/presentation/design.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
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
    createdAt: _originalDate,
    updatedAt: _originalDate,
  );
  repo.notes['n'] = note;
  addTearDown(repo.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        notesPort.overrideWithValue(repo),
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

void main() {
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
      expect(find.text('Abrir'), findsOneWidget);
      expect(repo.notes['n']!.plainText, 'Base');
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

  testWidgets(
    'the reading page indicator updates without rebuilding the note',
    (tester) async {
      final text = List.generate(
        80,
        (index) => 'Párrafo $index. Contenido de prueba para el modo lectura.',
      ).join('\n');
      await openEditor(tester, edit: false, text: text);
      tester.view.physicalSize = const Size(500, 340);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Lectura'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Mostrar indicador de páginas'));
      await tester.pumpAndSettle();

      final reader = tester.widget<NoteReader>(find.byType(NoteReader));
      final scroll = tester
          .widget<ListView>(find.byType(ListView).first)
          .controller!;
      final firstPage = find.textContaining('Página 1 / ', skipOffstage: false);
      final secondPage = find.textContaining(
        'Página 2 / ',
        skipOffstage: false,
      );
      expect(firstPage, findsOneWidget);

      scroll.jumpTo(scroll.position.viewportDimension + 1);
      await tester.pumpAndSettle();
      expect(secondPage, findsOneWidget);
      expect(tester.widget<NoteReader>(find.byType(NoteReader)), same(reader));

      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      expect(firstPage, findsOneWidget);
      expect(tester.widget<NoteReader>(find.byType(NoteReader)), same(reader));
      await tester.tap(find.byTooltip('Ocultar indicador de páginas'));
      await tester.pumpAndSettle();
      expect(firstPage, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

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
    expect(tester.widget<Math>(find.byType(Math)).parseError, isNull);
    await tester.tap(find.text('Insertar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(repo.notes['n']!.plainText, contains('Base$source'));

    await tester.tap(find.byTooltip('Lectura'));
    await tester.pumpAndSettle();
    expect(tester.widget<Math>(find.byType(Math)).parseError, isNull);
    expect(find.text('Base\uFFFC', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
  testWidgets(
    'add a topic inside the same note and save its date above the heading',
    (tester) async {
      const newTopic = 'Gestión de señales';
      final repo = await openEditor(tester);
      await tester.ensureVisible(find.text('Añadir tema'));
      await tester.tap(find.text('Añadir tema'));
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
