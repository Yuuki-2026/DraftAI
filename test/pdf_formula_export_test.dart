import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';

import 'package:draft_ai/core/security/secure_store.dart';
import 'package:draft_ai/features/capture/data/local_media_repository.dart';
import 'package:draft_ai/features/export/data/document_export.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/domain/note_document.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<DocumentExport> _createExporter() async {
  final root = await Directory.systemTemp.createTemp('draftai_formula_export');
  addTearDown(() => root.delete(recursive: true));
  final media = LocalMediaRepository(
    root,
    root,
    await VaultCipher.open(MemorySecureStore()),
    () => 'test-image',
  );
  return DocumentExport(media, root);
}

Note _note() {
  final date = DateTime.utc(2026, 1, 1);
  return Note(
    id: 'note',
    folderId: 'folder',
    title: 'Cuaderno de matemáticas',
    createdAt: date,
    updatedAt: date,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'PDF exports valid LaTeX as graphics and keeps invalid LaTeX as text',
    () async {
      final exporter = await _createExporter();
      final note = _note();
      final pdfImage = RegExp(r'/Subtype\s*/Image\b');

      for (final formula in [
        r'Antes \(\frac{1}{2}\) después.',
        r'\(x^{2}\)',
        r'\(\frac{1}{\sqrt{x}}\)',
        r'\[\frac{1}'
            '\n'
            r'{2}\]',
      ]) {
        final pdf = await exporter.buildPdf([
          note.copyWith(plainText: formula),
        ]);
        expect(latin1.decode(pdf), matches(pdfImage), reason: formula);
      }

      for (final text in ['Texto normal.', r'Antes \(\frac{1\) después.']) {
        final pdf = await exporter.buildPdf([note.copyWith(plainText: text)]);
        expect(latin1.decode(pdf), isNot(matches(pdfImage)), reason: text);
        expect(ascii.decode(pdf.take(5).toList()), '%PDF-');
      }
    },
  );

  test(
    'Word renders nested and multiline LaTeX alongside text and attachments',
    () async {
      final exporter = await _createExporter();
      final imageData = await rootBundle.load('assets/images/logo.png');
      final image = await exporter.media.store(
        PickedFile('Logo.png', 'image/png', imageData.buffer.asUint8List()),
      );
      const nested = r'\(\frac{1}{\sqrt{x}}\)';
      const multiline =
          r'\[\frac{1}'
          '\n'
          r'{2}\]';
      const invalid = r'\(\frac{1\)';
      const open = r'$$x +';
      const close = r'1$$';
      final note = _note().copyWith(
        attachments: [image],
        document: jsonEncode([
          {'insert': 'Antes $nested después.\n$multiline\n$invalid\n'},
          {
            'insert': {NoteDocument.mediaKey: image.id},
          },
          {'insert': '\n$open\n'},
          {
            'insert': {
              NoteDocument.tableKey: jsonEncode({
                'id': 'table',
                'rows': [
                  ['Materia'],
                ],
              }),
            },
          },
          {'insert': '\n$close\n'},
        ]),
      );

      final bytes = await exporter.buildWord([note]);
      final package = ZipDecoder().decodeBytes(bytes);
      final xml = utf8.decode(
        package.findFile('word/document.xml')!.content as List<int>,
      );
      final relationships = utf8.decode(
        package.findFile('word/_rels/document.xml.rels')!.content as List<int>,
      );
      expect(xml, contains('Antes </w:t>'));
      expect(xml, contains(' después.</w:t>'));
      expect(xml, contains('descr="$nested"'));
      expect(xml, contains('descr="${multiline.replaceAll('\n', '&#10;')}"'));
      expect(xml, contains('$invalid</w:t>'));
      expect(xml, contains('$open</w:t>'));
      expect(xml, contains('Materia</w:t>'));
      expect(xml, contains('$close</w:t>'));
      expect(xml, isNot(contains('1√(x)')));
      expect(RegExp(r'<wp:inline>').allMatches(xml), hasLength(3));
      for (var index = 1; index <= 3; index++) {
        expect(relationships, contains('Id="rId$index"'));
        expect(package.findFile('word/media/image$index.png'), isNotNull);
      }
    },
  );

  test(
    'TXT and Markdown preserve LaTeX when plain conversion would lose meaning',
    () async {
      final exporter = await _createExporter();
      const simple = r'\(\frac{1}{2}\)';
      const nested = r'\(\frac{1}{\sqrt{x}}\)';
      const multiline =
          r'\[\frac{1}'
          '\n'
          r'{2}\]';
      const arrow = r'\(a \rightarrow b\)';
      const unknown = r'\(\intop x\)';
      final note = _note().copyWith(
        document: jsonEncode([
          {'insert': '$simple $arrow\nAntes '},
          {
            'insert': r'\(\frac{1}{',
            'attributes': {'bold': true},
          },
          {
            'insert': r'\sqrt{x}',
            'attributes': {'italic': true},
          },
          {'insert': r'}\)'},
          {'insert': ' después.\n$multiline\n$unknown\n'},
          {
            'insert': 'Negrita $simple al final',
            'attributes': {'bold': true},
          },
          {'insert': '\n'},
        ]),
      );

      for (final markdown in [false, true]) {
        final text = exporter.plainText([note], markdown: markdown);
        expect(text, contains('(1)/(2) a → b'));
        expect(text, contains('Antes $nested después.'));
        expect(text, contains(multiline));
        expect(text, contains(unknown));
        expect(text, isNot(contains('1√(x)')));
        const boldText = 'Negrita (1)/(2) al final';
        expect(text, contains(markdown ? '**$boldText**' : boldText));
      }
    },
  );
}
