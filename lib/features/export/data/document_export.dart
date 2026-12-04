import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:path/path.dart' as p;

import '../../notes/domain/entities.dart';
import '../../notes/domain/note_document.dart';
import '../../notes/domain/ports.dart';
import '../../notes/data/note_mapper.dart';
import 'export_formula.dart';

class DocumentExport
    implements ConfigurableExportService, PlainTextExportService {
  final MediaRepository media;
  final Directory cache;
  DocumentExport(this.media, this.cache);

  static final _formulaPattern = RegExp(
    r'\$\$([\s\S]+?)\$\$|\\\[([\s\S]+?)\\\]|\\\(([\s\S]+?)\\\)|(?<!\\)\$([^\n$]+?)(?<!\\)\$',
  );

  static String _formulaSource(Match match) =>
      match[1] ?? match[2] ?? match[3] ?? match[4]!;

  static bool _isDisplayFormula(Match match) =>
      match[1] != null || match[2] != null;

  Future<void> _share(String name, List<int> bytes, String mime) async {
    final dir = Directory(p.join(cache.path, 'draftai_exports'));
    await dir.create(recursive: true);
    final file = File(p.join(dir.path, name));
    await file.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: mime)],
        subject: 'Apuntes de DraftAI',
      ),
    );
  }

  String _safeName(String value) {
    final cleaned = value
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_')
        .replaceAll(RegExp(r'\.{2,}'), '.')
        .trim()
        .replaceAll(RegExp(r'[. ]+$'), '');
    final result = cleaned.isEmpty ? 'Apunte' : cleaned;
    return result.length > 72 ? result.substring(0, 72) : result;
  }

  String _attachmentName(String value) {
    final name = value
        .split(RegExp(r'[/\\]'))
        .last
        .replaceAll(RegExp(r'[\r\n<>]'), '_');
    return name.isEmpty ? 'archivo' : name;
  }

  static const _mathSymbols = {
    r'\,': ' ',
    r'\;': ' ',
    r'\quad': '  ',
    r'\cdot': ' · ',
    r'\times': ' × ',
    r'\div': ' ÷ ',
    r'\pm': ' ± ',
    r'\leq': ' ≤ ',
    r'\geq': ' ≥ ',
    r'\neq': ' ≠ ',
    r'\approx': ' ≈ ',
    r'\rightarrow': ' → ',
    r'\infty': '∞',
    r'\pi': 'π',
    r'\theta': 'θ',
    r'\alpha': 'α',
    r'\beta': 'β',
    r'\gamma': 'γ',
    r'\lambda': 'λ',
    r'\mu': 'μ',
    r'\sigma': 'σ',
    r'\omega': 'ω',
    r'\sum': '∑',
    r'\int': '∫',
    r'\sin': 'sin',
    r'\cos': 'cos',
    r'\tan': 'tan',
    r'\log': 'log',
    r'\ln': 'ln',
    r'\lim': 'lim',
    r'\max': 'max',
    r'\min': 'min',
  };

  String? _mathText(String source) {
    final value = source
        .replaceAllMapped(
          RegExp(r'\\(?:[a-zA-Z]+|.)'),
          (match) => _mathSymbols[match[0]] ?? match[0]!,
        )
        .replaceAllMapped(
          RegExp(r'\\frac\{([^{}]*)\}\{([^{}]*)\}'),
          (match) => '(${match[1]})/(${match[2]})',
        )
        .replaceAllMapped(
          RegExp(r'\\sqrt\{([^{}]*)\}'),
          (match) => '√(${match[1]})',
        )
        .replaceAllMapped(RegExp(r'\^\{([^{}]+)\}'), (m) => '^(${m[1]})')
        .replaceAllMapped(RegExp(r'_\{([^{}]+)\}'), (m) => '_(${m[1]})');
    // Unhandled TeX syntax can carry meaning. Keep the original formula.
    if (RegExp(r'[\\{}&]').hasMatch(value)) return null;
    final readable = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    return readable.isEmpty ? null : readable;
  }

  String _readableText(String source) => source.replaceAllMapped(
    _formulaPattern,
    (match) => _mathText(_formulaSource(match)) ?? match[0]!,
  );

  Iterable<Map<String, dynamic>> _textExportOperations(Note note) sync* {
    final delta = NoteDocument.delta(note);
    var index = 0;
    while (index < delta.length) {
      if (delta[index]['insert'] is! String) {
        yield delta[index++];
        continue;
      }

      var run = index;
      final buffer = StringBuffer();
      final runEnds = <int>[];
      while (index < delta.length && delta[index]['insert'] is String) {
        buffer.write(delta[index++]['insert']);
        runEnds.add(buffer.length);
      }
      final text = buffer.toString();
      var offset = 0;
      var runStart = 0;

      List<Map<String, dynamic>> takeUntil(int end, {bool keep = true}) {
        final fragments = <Map<String, dynamic>>[];
        while (offset < end) {
          final op = delta[run];
          final value = op['insert'] as String;
          final runEnd = runStart + value.length;
          final stop = end < runEnd ? end : runEnd;
          if (keep && stop > offset) {
            fragments.add({
              ...op,
              'insert': value.substring(offset - runStart, stop - runStart),
            });
          }
          offset = stop;
          if (offset == runEnd) {
            run++;
            runStart = runEnd;
          }
        }
        return fragments;
      }

      var boundary = 0;
      for (final match in _formulaPattern.allMatches(text)) {
        while (runEnds[boundary] <= match.start) {
          boundary++;
        }
        final source = match[0]!;
        // Leave ordinary same-run formulas in their original style span.
        if (match.end <= runEnds[boundary] && !source.contains('\n')) continue;

        yield* takeUntil(match.start);
        // Consume the source runs without writing Markdown emphasis inside TeX.
        takeUntil(match.end, keep: false);
        yield {
          'insert': _mathText(_formulaSource(match)) ?? source,
          'verbatimFormula': true,
        };
      }
      yield* takeUntil(text.length);
    }
  }

  Future<void> _shareFiles(List<(String, Uint8List, String)> files) async {
    final dir = Directory(p.join(cache.path, 'draftai_exports'));
    await dir.create(recursive: true);
    final exported = <XFile>[];
    for (final (name, bytes, mime) in files) {
      final file = File(p.join(dir.path, name));
      await file.writeAsBytes(bytes, flush: true);
      exported.add(XFile(file.path, mimeType: mime));
    }
    await SharePlus.instance.share(
      ShareParams(files: exported, subject: 'Apuntes de DraftAI'),
    );
  }

  @override
  Future<void> export(List<Note> notes, ExportFormat format) async {
    await exportConfigured(
      notes: notes,
      format: format,
      options: const ExportOptions(),
      separateFiles: false,
    );
  }

  @override
  Future<void> exportConfigured({
    required List<Note> notes,
    required ExportFormat format,
    required ExportOptions options,
    required bool separateFiles,
  }) async {
    if (notes.isEmpty) throw const AppFailure('Selecciona al menos un apunte.');
    final formatExtension = switch (format) {
      ExportFormat.pdf => 'pdf',
      ExportFormat.word => 'docx',
      ExportFormat.text => 'txt',
      ExportFormat.markdown => 'md',
    };
    final mime = switch (format) {
      ExportFormat.pdf => 'application/pdf',
      ExportFormat.word => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      _ => 'text/plain',
    };
    final batches = separateFiles && notes.length > 1
        ? notes.map((note) => [note]).toList()
        : [notes];
    final shared = <(String, Uint8List, String)>[];
    final usedNames = <String, int>{};
    for (final batch in batches) {
      final title = batch.length == 1 ? batch.single.title : 'Apuntes';
      final base = _safeName(title);
      final occurrence = (usedNames[base] ?? 0) + 1;
      usedNames[base] = occurrence;
      final suffix = occurrence > 1 ? '-$occurrence' : '';
      final filename = '$base$suffix.$formatExtension';
      Uint8List bytes;
      if (format == ExportFormat.pdf) {
        bytes = await buildPdf(batch, options: options);
      } else if (format == ExportFormat.word) {
        bytes = await buildWord(batch, options: options);
      } else {
        bytes = Uint8List.fromList(
          utf8.encode(
            plainText(batch, markdown: format == ExportFormat.markdown),
          ),
        );
      }
      shared.add((filename, bytes, mime));
    }
    if (shared.length == 1) {
      final (name, bytes, fileMime) = shared.single;
      await _share(name, bytes, fileMime);
    } else {
      await _shareFiles(shared);
    }
  }

  List<List<String>> _tableRows(String data) {
    final rows = NoteDocument.tableRows(data);
    final columns = rows.fold<int>(
      0,
      (width, row) => row.length > width ? row.length : width,
    );
    return [
      for (final row in rows)
        [
          for (var column = 0; column < columns; column++)
            column < row.length ? _readableText(row[column]) : '',
        ],
    ];
  }

  void _writeTextTable(
    StringBuffer out,
    String data, {
    required bool markdown,
  }) {
    final rows = _tableRows(data);
    for (final (index, row) in rows.indexed) {
      if (!markdown) {
        out.writeln(
          row
              .map((cell) => cell.replaceAll(RegExp(r'[\r\n]+'), ' / '))
              .join(' | '),
        );
        continue;
      }
      final cells = row.map(
        (cell) => cell
            .replaceAll(r'\', r'\\')
            .replaceAll('|', r'\|')
            .replaceAll('&', '&amp;')
            .replaceAll('<', '&lt;')
            .replaceAll('>', '&gt;')
            .replaceAll(RegExp(r'\r?\n'), '<br>'),
      );
      out.writeln('| ${cells.join(' | ')} |');
      if (index == 0) {
        out.writeln('| ${List.filled(row.length, '---').join(' | ')} |');
      }
    }
  }

  pw.Table _pdfTable(String data) => pw.Table(
    border: pw.TableBorder.all(color: PdfColors.grey600, width: .55),
    children: [
      for (final (index, row) in _tableRows(data).indexed)
        pw.TableRow(
          decoration: index == 0
              ? const pw.BoxDecoration(color: PdfColors.grey200)
              : null,
          children: [
            for (final cell in row)
              pw.Padding(
                padding: const pw.EdgeInsets.all(5),
                child: pw.Text(
                  cell.replaceAll(RegExp(r'[\r\n]+'), ' '),
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: index == 0
                        ? pw.FontWeight.bold
                        : pw.FontWeight.normal,
                  ),
                ),
              ),
          ],
        ),
    ],
  );

  void _writeWordTable(StringBuffer out, String data, int widthTwips) {
    final rows = _tableRows(data);
    if (rows.isEmpty) return;
    final width = widthTwips ~/ rows.first.length;
    const edges = ['top', 'left', 'bottom', 'right', 'insideH', 'insideV'];
    out.write(
      '<w:tbl><w:tblPr><w:tblW w:w="$widthTwips" w:type="dxa"/><w:tblBorders>',
    );
    for (final edge in edges) {
      out.write('<w:$edge w:val="single" w:sz="4" w:color="7A7A7A"/>');
    }
    out.write('</w:tblBorders></w:tblPr><w:tblGrid>');
    for (final _ in rows.first) {
      out.write('<w:gridCol w:w="$width"/>');
    }
    out.write('</w:tblGrid>');
    for (final row in rows) {
      out.write('<w:tr>');
      for (final cell in row) {
        final value = cell
            .split('\n')
            .map((line) => '<w:t xml:space="preserve">${_xml(line)}</w:t>')
            .join('<w:br/>');
        out.write(
          '<w:tc><w:tcPr><w:tcW w:w="$width" w:type="dxa"/></w:tcPr>'
          '<w:p><w:r>$value</w:r></w:p></w:tc>',
        );
      }
      out.write('</w:tr>');
    }
    out.write('</w:tbl>');
  }

  @override
  String plainText(List<Note> notes, {required bool markdown}) {
    final documents = <String>[];
    for (final note in notes) {
      final out = StringBuffer();
      out.writeln('${markdown ? '# ' : ''}${_readableText(note.title)}');
      if (note.topic.trim().isNotEmpty) {
        out.writeln(
          '${markdown ? '**' : ''}${_readableText(note.topic)}${markdown ? '**' : ''}',
        );
      }
      out.writeln();
      var line = StringBuffer();
      for (final op in _textExportOperations(note)) {
        final insert = op['insert'];
        if (insert is String) {
          if (op['verbatimFormula'] == true) {
            line.write(insert);
            continue;
          }
          final attributes = op['attributes'] is Map
              ? op['attributes'] as Map
              : const {};
          final pieces = insert.split('\n');
          for (var index = 0; index < pieces.length; index++) {
            final piece = _readableText(pieces[index]);
            if (markdown && piece.isNotEmpty) {
              line.write(
                '${attributes['bold'] == true ? '**' : ''}'
                '${attributes['italic'] == true ? '*' : ''}'
                '$piece'
                '${attributes['italic'] == true ? '*' : ''}'
                '${attributes['bold'] == true ? '**' : ''}',
              );
            } else {
              line.write(piece);
            }
            if (index < pieces.length - 1) {
              final heading = markdown
                  ? (attributes['header'] as int? ?? 0).clamp(0, 6)
                  : 0;
              final text = line.toString();
              if (heading > 0) {
                out.write('${'#' * heading} $text');
              } else if (markdown && attributes['list'] == 'bullet') {
                out.write('- $text');
              } else {
                out.write(text);
              }
              out.write('\n');
              line = StringBuffer();
            }
          }
        } else if (insert is Map) {
          final id = NoteDocument.mediaId(insert[NoteDocument.mediaKey]);
          if (id != null) {
            final attachment = note.attachments
                .where((a) => a.id == id)
                .firstOrNull;
            if (attachment?.mime.startsWith('image/') == true) {
              line.write('<<${_attachmentName(attachment!.name)}>>');
            }
          }
          final table = insert[NoteDocument.tableKey];
          if (table is String && NoteDocument.tableRows(table).isNotEmpty) {
            if (line.isNotEmpty) out.writeln(line.toString());
            line.clear();
            out.writeln();
            _writeTextTable(out, table, markdown: markdown);
          }
        }
      }
      out.write(line.toString());
      documents.add(out.toString().trimRight());
    }
    return documents.join('\n\n${markdown ? '---' : '────────────────'}\n\n');
  }

  List<DocumentPart> _orderedParts(Note note, ExportOptions options) {
    final parts = NoteDocument.parts(note);
    final order = options.partOrder[note.id];
    if (order == null || order.isEmpty) return parts;
    final seen = <int>{};
    final indexes = <int>[
      for (final index in order)
        if (index >= 0 && index < parts.length && seen.add(index)) index,
      for (var index = 0; index < parts.length; index++)
        if (seen.add(index)) index,
    ];
    return indexes.map((index) => parts[index]).toList();
  }

  Iterable<DocumentPart> _mergeFormulaParts(List<DocumentPart> parts) sync* {
    bool canJoin(DocumentPart part) =>
        part.attachmentId == null && !part.isTable;

    var index = 0;
    while (index < parts.length) {
      if (!canJoin(parts[index])) {
        yield parts[index++];
        continue;
      }
      var end = index;
      while (end < parts.length && canJoin(parts[end])) {
        end++;
      }
      final text = parts
          .getRange(index, end)
          .map((part) => part.text)
          .join('\n');
      final matches = _formulaPattern
          .allMatches(text)
          .where((match) => match.group(0)!.contains('\n'))
          .iterator;
      var hasMatch = matches.moveNext();
      var start = 0;
      // Keep the preview's part order and only rejoin lines within a formula.
      for (; index < end; index++) {
        final part = parts[index];
        var stop = start + part.text.length;
        if (hasMatch && matches.current.start < stop) {
          do {
            while (stop < matches.current.end) {
              stop += 1 + parts[++index].text.length;
            }
            hasMatch = matches.moveNext();
          } while (hasMatch && matches.current.start < stop);
          yield DocumentPart(
            text: text.substring(start, stop),
            heading: part.heading,
            bullet: part.bullet,
          );
        } else {
          yield part;
        }
        start = stop + 1;
      }
    }
  }

  Future<pw.RichText> _pdfText(
    String text,
    double maxWidth, {
    pw.TextStyle? style,
    pw.TextAlign? align,
    pw.TextOverflow? overflow,
  }) async {
    final spans = <pw.InlineSpan>[];
    var cursor = 0;
    for (final match in _formulaPattern.allMatches(text)) {
      if (cursor < match.start) {
        spans.add(pw.TextSpan(text: text.substring(cursor, match.start)));
      }
      final image = await renderExportFormula(
        _formulaSource(match),
        display: _isDisplayFormula(match),
        fontSize: style?.fontSize ?? pw.TextStyle.defaultStyle().fontSize!,
        maxWidth: maxWidth,
      );
      spans.add(
        image == null
            ? pw.TextSpan(text: match[0])
            : pw.WidgetSpan(
                baseline: image.baseline,
                child: pw.Image(
                  pw.MemoryImage(image.bytes),
                  width: image.width,
                  height: image.height,
                ),
              ),
      );
      cursor = match.end;
    }
    return pw.RichText(
      text: cursor == 0
          ? pw.TextSpan(text: text, style: style)
          : pw.TextSpan(
              style: style,
              children: [
                ...spans,
                if (cursor < text.length)
                  pw.TextSpan(text: text.substring(cursor)),
              ],
            ),
      textAlign: align,
      overflow: overflow,
    );
  }

  Future<(double, double)> _imageSize(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      final frame = await codec.getNextFrame();
      try {
        return (frame.image.width.toDouble(), frame.image.height.toDouble());
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  Future<Uint8List> buildPdf(
    List<Note> notes, {
    ExportOptions options = const ExportOptions(),
  }) async {
    final data = await rootBundle.load('assets/fonts/Inter.ttf');
    final font = pw.Font.ttf(data);
    final math = pw.Font.ttf(
      await rootBundle.load('assets/fonts/NotoSansMath.ttf'),
    );
    final doc = pw.Document(
      theme: pw.ThemeData.withFont(
        base: font,
        bold: font,
        fontFallback: [math],
      ),
    );
    final margin = options.pageMargin.clamp(18, 80).toDouble();
    final contentWidth = PdfPageFormat.a4.width - 2 * margin;
    for (final note in notes) {
      final content = <pw.Widget>[];
      for (final part in _mergeFormulaParts(_orderedParts(note, options))) {
        if (part.attachmentId != null) {
          final attachment = note.attachments
              .where((a) => a.id == part.attachmentId)
              .firstOrNull;
          if (attachment != null && attachment.mime.startsWith('image/')) {
            final bytes = await media.read(attachment);
            final (imageWidth, imageHeight) = await _imageSize(bytes);
            final factor =
                (options.imageWidths[attachment.id] ?? part.imageWidth)
                    .clamp(.2, 1.0)
                    .toDouble();
            final width = (contentWidth * factor)
                .clamp(80, contentWidth)
                .toDouble();
            final alignment = switch (options.imageAlignments[attachment.id] ??
                part.imageAlignment) {
              'left' => pw.Alignment.centerLeft,
              'right' => pw.Alignment.centerRight,
              _ => pw.Alignment.center,
            };
            content.add(
              pw.Align(
                alignment: alignment,
                child: pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 10),
                  child: pw.Image(
                    pw.MemoryImage(bytes),
                    width: width,
                    height: (width * imageHeight / imageWidth)
                        .clamp(1, 640)
                        .toDouble(),
                    fit: pw.BoxFit.contain,
                  ),
                ),
              ),
            );
          } else if (attachment != null) {
            content.add(
              pw.Paragraph(
                text:
                    '[${attachment.mime == 'application/pdf' ? 'PDF' : 'Archivo'}: ${_attachmentName(attachment.name)}]',
              ),
            );
          }
        } else if (part.tableData case final table?) {
          content.add(_pdfTable(table));
          content.add(pw.SizedBox(height: 7));
        } else if (RegExp(r'^\d{2}/\d{2}/\d{4}$').hasMatch(part.text.trim())) {
          content.add(
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 8, bottom: 2),
              child: pw.Text(
                part.text,
                style: const pw.TextStyle(
                  fontSize: 9,
                  color: PdfColors.grey700,
                ),
              ),
            ),
          );
        } else if (part.heading > 0) {
          content.add(
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 7, bottom: 4),
              child: await _pdfText(
                part.text,
                contentWidth,
                style: pw.TextStyle(
                  fontSize: (options.titleSize - part.heading * 3)
                      .clamp(11, 32)
                      .toDouble(),
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
          );
        } else {
          content.add(
            pw.Container(
              margin: const pw.EdgeInsets.only(bottom: 5 * PdfPageFormat.mm),
              child: await _pdfText(
                '${part.bullet ? '• ' : ''}${part.text}',
                contentWidth,
                style: const pw.TextStyle(lineSpacing: 3),
                align: pw.TextAlign.justify,
                overflow: pw.TextOverflow.span,
              ),
            ),
          );
        }
      }
      final footerText = options.footer.trim();
      final title = await _pdfText(
        note.title,
        contentWidth,
        style: pw.TextStyle(
          fontSize: options.titleSize.clamp(16, 36).toDouble(),
          fontWeight: pw.FontWeight.bold,
        ),
      );
      final topic = note.topic.isEmpty
          ? null
          : await _pdfText(note.topic, contentWidth);
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          maxPages: 200,
          margin: pw.EdgeInsets.all(margin),
          header: options.includeDate
              ? (_) => pw.Text(
                  'DraftAI · ${note.createdAt.toLocal().toIso8601String().substring(0, 10)}',
                  style: const pw.TextStyle(fontSize: 9),
                )
              : null,
          footer: options.showPageNumbers || footerText.isNotEmpty
              ? (c) => pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    if (footerText.isNotEmpty)
                      pw.Expanded(
                        child: pw.Text(
                          footerText,
                          style: const pw.TextStyle(fontSize: 9),
                        ),
                      )
                    else
                      pw.SizedBox(),
                    if (options.showPageNumbers)
                      pw.Text(
                        '${c.pageNumber} / ${c.pagesCount}',
                        style: const pw.TextStyle(fontSize: 9),
                      ),
                  ],
                )
              : null,
          build: (_) => [
            title,
            if (topic != null)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 6, bottom: 10),
                child: topic,
              ),
            ...content,
          ],
        ),
      );
    }
    return doc.save();
  }

  String _xml(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  void _add(Archive a, String name, String value) {
    final b = utf8.encode(value);
    a.addFile(ArchiveFile(name, b.length, b));
  }

  Future<Uint8List> buildWord(
    List<Note> notes, {
    ExportOptions options = const ExportOptions(),
  }) async {
    final zip = Archive();
    final body = StringBuffer();
    final rels = StringBuffer();
    var imageId = 0;
    const emusPerPoint = 12700;
    const twipsPerPoint = 20;
    const maxImageHeightEmu = 468 * emusPerPoint;
    final marginPoints = options.pageMargin.clamp(18, 80);
    final marginTwips = (marginPoints * twipsPerPoint).round();
    final widthEmu =
        ((PdfPageFormat.a4.width - 2 * marginPoints) * emusPerPoint).round();

    String addPicture({
      required Uint8List bytes,
      required String extension,
      required int imageWidth,
      required int imageHeight,
      String? description,
    }) {
      imageId++;
      final altText = description == null
          ? ''
          : ' descr="${_xml(description).replaceAll('\n', '&#10;')}"';
      zip.addFile(
        ArchiveFile('word/media/image$imageId.$extension', bytes.length, bytes),
      );
      rels.write(
        '<Relationship Id="rId$imageId" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/image$imageId.$extension"/>',
      );
      return '<w:r><w:drawing><wp:inline><wp:extent cx="$imageWidth" cy="$imageHeight"/><wp:docPr id="$imageId" name="Imagen $imageId"$altText/><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic><pic:nvPicPr><pic:cNvPr id="$imageId" name="Imagen"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed="rId$imageId"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$imageWidth" cy="$imageHeight"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r>';
    }

    Future<void> writeParagraph(
      String text, {
      String paragraphProperties = '',
      String runProperties = '',
      double fontSize = 11,
    }) async {
      body.write('<w:p>$paragraphProperties');
      void writeRun(String value) {
        if (value.isEmpty) return;
        final contents = value
            .split('\n')
            .map((line) => '<w:t xml:space="preserve">${_xml(line)}</w:t>')
            .join('<w:br/>');
        body.write('<w:r>$runProperties$contents</w:r>');
      }

      var offset = 0;
      for (final match in _formulaPattern.allMatches(text)) {
        writeRun(text.substring(offset, match.start));
        final formula = await renderExportFormula(
          _formulaSource(match),
          display: _isDisplayFormula(match),
          fontSize: fontSize,
          maxWidth: widthEmu / emusPerPoint,
        );
        if (formula == null) {
          writeRun(match[0]!);
        } else {
          body.write(
            addPicture(
              bytes: formula.bytes,
              extension: 'png',
              imageWidth: (formula.width * emusPerPoint).round().clamp(
                1,
                widthEmu,
              ),
              imageHeight: (formula.height * emusPerPoint).round().clamp(
                1,
                maxImageHeightEmu,
              ),
              description: match[0],
            ),
          );
        }
        offset = match.end;
      }
      writeRun(text.substring(offset));
      body.write('</w:p>');
    }

    for (var noteIndex = 0; noteIndex < notes.length; noteIndex++) {
      final n = notes[noteIndex];
      final titleSize = (options.titleSize.clamp(16, 36) * 2).round();
      await writeParagraph(
        n.title,
        paragraphProperties: '<w:pPr><w:outlineLvl w:val="0"/></w:pPr>',
        runProperties: '<w:rPr><w:b/><w:sz w:val="$titleSize"/></w:rPr>',
        fontSize: titleSize / 2,
      );
      if (n.topic.isNotEmpty) {
        await writeParagraph(n.topic);
      }
      if (options.includeDate) {
        body.write(
          '<w:p><w:r><w:rPr><w:sz w:val="18"/></w:rPr><w:t>${n.createdAt.toLocal().toIso8601String().substring(0, 10)}</w:t></w:r></w:p>',
        );
      }
      for (final part in _mergeFormulaParts(_orderedParts(n, options))) {
        if (part.tableData case final table?) {
          _writeWordTable(
            body,
            table,
            ((PdfPageFormat.a4.width - 2 * marginPoints) * twipsPerPoint)
                .round(),
          );
          continue;
        }
        if (part.attachmentId == null) {
          final text = '${part.bullet ? '• ' : ''}${part.text}';
          if (part.heading > 0) {
            final headingSize =
                ((options.titleSize - part.heading * 3).clamp(11, 32) * 2)
                    .round();
            await writeParagraph(
              text,
              paragraphProperties:
                  '<w:pPr><w:outlineLvl w:val="${part.heading - 1}"/></w:pPr>',
              runProperties:
                  '<w:rPr><w:b/><w:sz w:val="$headingSize"/></w:rPr>',
              fontSize: headingSize / 2,
            );
          } else {
            await writeParagraph(text);
          }
          continue;
        }
        final a = n.attachments
            .where((a) => a.id == part.attachmentId)
            .firstOrNull;
        if (a == null) continue;
        if (!a.mime.startsWith('image/')) {
          body.write(
            '<w:p><w:r><w:t>${_xml('[Adjunto: ${_attachmentName(a.name)}]')}</w:t></w:r></w:p>',
          );
          continue;
        }
        final paragraphAlignment = switch (options.imageAlignments[a.id] ??
            part.imageAlignment) {
          'left' => 'left',
          'right' => 'right',
          _ => 'center',
        };
        var extension = a.mime == 'image/png' ? 'png' : 'jpg';
        var bytes = await media.read(a);
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        var imageWidth =
            (widthEmu *
                    (options.imageWidths[a.id] ?? part.imageWidth).clamp(
                      .2,
                      1.0,
                    ))
                .round()
                .clamp(1, widthEmu);
        var imageHeight = (imageWidth * frame.image.height / frame.image.width)
            .round();
        if (imageHeight > maxImageHeightEmu) {
          imageWidth =
              (maxImageHeightEmu * frame.image.width / frame.image.height)
                  .round();
          imageHeight = maxImageHeightEmu;
        }
        if (a.mime != 'image/png' && a.mime != 'image/jpeg') {
          final converted = await frame.image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (converted == null) {
            throw const AppFailure('No se pudo preparar una imagen para Word.');
          }
          bytes = converted.buffer.asUint8List();
          extension = 'png';
        }
        frame.image.dispose();
        codec.dispose();
        body.write('<w:p><w:pPr><w:jc w:val="$paragraphAlignment"/></w:pPr>');
        body.write(
          addPicture(
            bytes: bytes,
            extension: extension,
            imageWidth: imageWidth,
            imageHeight: imageHeight,
          ),
        );
        body.write('</w:p>');
      }
      if (noteIndex < notes.length - 1) {
        body.write('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');
      }
    }
    final hasFooter =
        options.showPageNumbers || options.footer.trim().isNotEmpty;
    if (hasFooter) {
      rels.write(
        '<Relationship Id="rIdFooter1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/>',
      );
      final footerText = _xml(options.footer.trim());
      final pageField = options.showPageNumbers
          ? '<w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r>'
          : '';
      _add(
        zip,
        'word/footer1.xml',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:ftr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:t>$footerText</w:t></w:r>$pageField</w:p></w:ftr>',
      );
      _add(
        zip,
        '_rels/.rels',
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>',
      );
      _add(
        zip,
        'word/_rels/document.xml.rels',
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">$rels</Relationships>',
      );
      _add(
        zip,
        'word/document.xml',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><w:body>$body<w:sectPr><w:footerReference w:type="default" r:id="rIdFooter1"/><w:pgMar w:top="$marginTwips" w:right="$marginTwips" w:bottom="$marginTwips" w:left="$marginTwips"/></w:sectPr></w:body></w:document>',
      );
      _add(
        zip,
        '[Content_Types].xml',
        '<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Default Extension="png" ContentType="image/png"/><Default Extension="jpg" ContentType="image/jpeg"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/><Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/></Types>',
      );
      return Uint8List.fromList(ZipEncoder().encode(zip));
    }
    _add(
      zip,
      '[Content_Types].xml',
      '<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Default Extension="png" ContentType="image/png"/><Default Extension="jpg" ContentType="image/jpeg"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>',
    );
    _add(
      zip,
      '_rels/.rels',
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>',
    );
    _add(
      zip,
      'word/_rels/document.xml.rels',
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">$rels</Relationships>',
    );
    _add(
      zip,
      'word/document.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><w:body>$body<w:sectPr><w:pgMar w:top="$marginTwips" w:right="$marginTwips" w:bottom="$marginTwips" w:left="$marginTwips"/></w:sectPr></w:body></w:document>',
    );
    return Uint8List.fromList(ZipEncoder().encode(zip));
  }

  @override
  Future<void> backup(Library library) async {
    await _share(
      'DraftAI-copia.zip',
      await buildBackup(library),
      'application/zip',
    );
  }

  Future<Uint8List> buildBackup(Library library) async {
    final zip = Archive();
    _add(
      zip,
      'library.json',
      jsonEncode({
        'version': 1,
        'folders': library.folders
            .map((f) => {'id': f.id, 'name': f.name, 'color': f.color})
            .toList(),
        'categories': library.categories
            .map((c) => {'id': c.id, 'folderId': c.folderId, 'name': c.name})
            .toList(),
        'notes': library.notes
            .map((n) => jsonDecode(NoteMapper.encode(n)))
            .toList(),
      }),
    );
    for (final n in library.notes) {
      for (final a in n.attachments) {
        final b = await media.read(a);
        zip.addFile(ArchiveFile('attachments/${a.id}', b.length, b));
      }
    }
    return Uint8List.fromList(ZipEncoder().encode(zip));
  }
}
