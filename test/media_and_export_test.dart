import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:draft_ai/core/security/secure_store.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/domain/note_document.dart';
import 'package:draft_ai/features/capture/data/local_media_repository.dart';
import 'package:draft_ai/features/export/data/document_export.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('media is encrypted on disk and exports are valid PDF and DOCX packages', () async {
    final root = await Directory.systemTemp.createTemp('draftai_export');
    try {
      var mediaId = 0;
      final media = LocalMediaRepository(
        Directory('${root.path}/media'),
        root,
        await VaultCipher.open(MemorySecureStore()),
        () => 'test_image_${mediaId++}',
      );
      // A 12 × 8 PNG keeps the aspect-ratio check independent of the app logo.
      final bytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAwAAAAICAIAAABChommAAAAFUlEQVR42mMUM5'
        '/DQAgwMRABhrciABWHAPlc6PsDAAAAAElFTkSuQmCC',
      );
      final attachment = await media.store(
        PickedFile('image.png', 'image/png', bytes),
      );
      expect(await media.read(attachment), bytes);
      expect(
        await File('${root.path}/media/test_image_0.bin').readAsBytes(),
        isNot(bytes),
      );
      await expectLater(
        media.read(const Attachment('../outside', 'bad.png', 'image/png')),
        throwsA(isA<AppFailure>()),
      );
      final now = DateTime.utc(2026, 10, 15);
      final note = Note(
        id: 'n',
        folderId: 'f',
        title: 'Cálculo & física <tema>',
        plainText: 'Primera línea.\nSegunda línea con acentos: áéíóú.',
        createdAt: now,
        updatedAt: now,
        attachments: [attachment],
      );
      final exporter = DocumentExport(media, root);
      final word = await exporter.buildWord([note]);
      final zip = ZipDecoder().decodeBytes(word);
      final xml = utf8.decode(
        zip.findFile('word/document.xml')!.content as List<int>,
      );
      expect(xml, contains('Cálculo &amp; física &lt;tema&gt;'));
      expect(
        xml,
        contains(
          '<w:pgMar w:top="720" w:right="720" w:bottom="720" w:left="720"',
        ),
      );
      _expectWordImageProportions(xml, 12 / 8);
      expect(zip.findFile('word/media/image1.png'), isNotNull);
      final webp = await media.store(
        PickedFile(
          'diagram.webp',
          'image/webp',
          base64Decode(
            'UklGRiQAAABXRUJQVlA4IBgAAAAwAQCdASoQAAgAAUAmJaQAA3AA/vz0AAA=',
          ),
        ),
      );
      final withWebp = await exporter.buildWord([
        note.copyWith(attachments: [webp]),
      ], options: const ExportOptions(pageMargin: 48, showPageNumbers: false));
      final convertedZip = ZipDecoder().decodeBytes(withWebp);
      expect(convertedZip.findFile('word/media/image1.png'), isNotNull);
      final webpXml = utf8.decode(
        convertedZip.findFile('word/document.xml')!.content as List<int>,
      );
      expect(
        webpXml,
        contains(
          '<w:pgMar w:top="960" w:right="960" w:bottom="960" w:left="960"',
        ),
      );
      _expectWordImageProportions(webpXml, 16 / 8);
      final pdf = await exporter.buildPdf([note]);
      expect(ascii.decode(pdf.take(5).toList()), '%PDF-');
      final tableNote = note.copyWith(
        document: jsonEncode([
          {'insert': 'Antes de la tabla\n'},
          {
            'insert': {
              NoteDocument.tableKey: jsonEncode({
                'rows': [
                  ['Producto', 'Precio'],
                  ['Pan & queso', 'S/ 5'],
                  ['A | B', 'S/ 9'],
                ],
              }),
            },
          },
          {'insert': '\nDespués de la tabla\n'},
        ]),
        attachments: [],
      );
      final plainTable = exporter.plainText([tableNote], markdown: false);
      final markdownTable = exporter.plainText([tableNote], markdown: true);
      expect(plainTable, contains('Producto | Precio'));
      expect(plainTable, contains('Pan & queso | S/ 5'));
      expect(markdownTable, contains('| --- | --- |'));
      expect(markdownTable, contains(r'| A \| B | S/ 9 |'));
      final tableWord = await exporter.buildWord([tableNote]);
      final tableZip = ZipDecoder().decodeBytes(tableWord);
      final tableXml = utf8.decode(
        tableZip.findFile('word/document.xml')!.content as List<int>,
      );
      expect('<w:tr>'.allMatches(tableXml), hasLength(3));
      expect('<w:tc>'.allMatches(tableXml), hasLength(6));
      expect(tableXml, contains('Pan &amp; queso'));
      expect(
        tableXml.indexOf('<w:tbl>'),
        greaterThan(tableXml.indexOf('Antes de la tabla')),
      );
      expect(
        tableXml.indexOf('</w:tbl>'),
        lessThan(tableXml.indexOf('Después de la tabla')),
      );
      final tablePdf = await exporter.buildPdf([tableNote]);
      final out = Directory('artifacts/test_exports');
      await out.create(recursive: true);
      await File('${out.path}/tabla-correctivo.pdf').writeAsBytes(tablePdf);
      await File('${out.path}/tabla-correctivo.docx').writeAsBytes(tableWord);
      await File('${out.path}/apunte.pdf').writeAsBytes(pdf);
      await File('${out.path}/apunte.docx').writeAsBytes(word);
      await media.delete(attachment);
      await media.delete(webp);
      expect(await media.storageBytes(), 0);
    } finally {
      await root.delete(recursive: true);
    }
  });
}

void _expectWordImageProportions(String xml, double originalAspectRatio) {
  const emusPerPoint = 12700;
  const maxImageHeight = 468 * emusPerPoint;
  final extent = RegExp(r'<wp:extent cx="(\d+)" cy="(\d+)"/>').firstMatch(xml);
  expect(extent, isNotNull);
  final width = int.parse(extent!.group(1)!);
  final height = int.parse(extent.group(2)!);
  expect(height, inInclusiveRange(1, maxImageHeight));
  expect(width / height, closeTo(originalAspectRatio, 0.000001));
}
