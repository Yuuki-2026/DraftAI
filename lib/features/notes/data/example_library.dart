import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/widgets.dart' as pw;

import '../domain/entities.dart';
import '../domain/folder_names.dart';
import '../domain/note_document.dart';
import '../domain/note_sections.dart';
import '../domain/ports.dart';

typedef _ExampleCourse = ({String name, int color, List<_ExampleNote> notes});
typedef _ExampleNote = ({
  String topic,
  String createdOn,
  String updatedOn,
  String content,
  _ExampleMedia media,
});

enum _ExampleMedia { none, diagrams, pdf }

/// Explicit opt-in fixtures. No examples are loaded at app startup.
class ExampleLibrary implements ExampleService {
  final NotesRepository notes;
  final MediaRepository media;
  final String Function() newId;
  bool _busy = false;

  ExampleLibrary(this.notes, this.media, this.newId);

  @override
  Future<int> load() => _run(() async {
    final library = await notes.load();
    if (library.notes.any((note) => note.id.startsWith('demo_'))) {
      throw const AppFailure('Los ejemplos ya están cargados.');
    }

    final prefix = 'demo_${newId()}_';
    final folderNames = library.folders.map((folder) => folder.name).toList();
    final courses = await _loadExampleCourses();
    final files = await _createMedia();
    final stored = <Attachment>[];
    var count = 0;
    try {
      for (final (courseIndex, course) in courses.indexed) {
        final folder = Folder(
          '${prefix}folder$courseIndex',
          FolderNames.available(course.name, folderNames),
          course.color,
        );
        await notes.saveFolder(folder);
        folderNames.add(folder.name);
        for (final (index, sample) in course.notes.indexed) {
          final attachments = <Attachment>[];
          for (final file in files[sample.media] ?? const <PickedFile>[]) {
            final attachment = await media.store(file);
            stored.add(attachment);
            attachments.add(attachment);
          }
          final note = _makeNote(
            sample,
            id: '${prefix}note$count',
            folderId: folder.id,
            unit: index + 1,
            attachments: attachments,
          );
          await notes.save(note, reason: 'Ejemplo opcional');
          count++;
        }
      }
    } catch (_) {
      await _clear(prefix, staged: stored);
      rethrow;
    }
    return count;
  });

  static Future<List<_ExampleCourse>> _loadExampleCourses() async {
    final raw = await rootBundle.loadString('assets/data/example_courses.json');
    final decoded = jsonDecode(raw) as List<dynamic>;
    return [
      for (final course in decoded.cast<Map<String, dynamic>>())
        (
          name: course['name'] as String,
          color: course['color'] as int,
          notes: [
            for (final note
                in (course['notes'] as List<dynamic>)
                    .cast<Map<String, dynamic>>())
              (
                topic: note['topic'] as String,
                createdOn: note['createdOn'] as String,
                updatedOn: note['updatedOn'] as String,
                media: _ExampleMedia.values.byName(note['media'] as String),
                content: note['content'] as String,
              ),
          ],
        ),
    ];
  }

  static Note _makeNote(
    _ExampleNote sample, {
    required String id,
    required String folderId,
    required int unit,
    required List<Attachment> attachments,
  }) {
    final operations = NoteDocument.formatted(sample.content.trim());
    if (attachments.isNotEmpty) {
      operations.addAll(NoteDocument.formatted('### Material de práctica'));
      for (final attachment in attachments) {
        operations.addAll([
          {
            'insert': {NoteDocument.mediaKey: attachment.id},
          },
          {'insert': '\n'},
        ]);
      }
    }
    return NoteSections.compactDates(
      Note(
        id: id,
        folderId: folderId,
        title: 'Unidad $unit',
        topic: sample.topic,
        plainText: operations
            .map((operation) => operation['insert'])
            .whereType<String>()
            .join()
            .trimRight(),
        document: jsonEncode(operations),
        attachments: attachments,
        createdAt: DateTime.parse('${sample.createdOn}T12:00:00').toUtc(),
        updatedAt: DateTime.parse('${sample.updatedOn}T12:00:00').toUtc(),
      ),
    );
  }

  Future<T> _run<T>(Future<T> Function() action) async {
    if (_busy) {
      throw const AppFailure('Espera a que termine la operación actual.');
    }
    _busy = true;
    try {
      return await action();
    } finally {
      _busy = false;
    }
  }

  static Future<Map<_ExampleMedia, List<PickedFile>>> _createMedia() async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawColor(const ui.Color(0xFFF7F8FA), ui.BlendMode.src);
    final pen = ui.Paint()
      ..color = const ui.Color(0xFF246579)
      ..strokeWidth = 4
      ..style = ui.PaintingStyle.stroke;
    canvas.drawLine(const ui.Offset(35, 190), const ui.Offset(390, 190), pen);
    canvas.drawLine(const ui.Offset(35, 190), const ui.Offset(35, 20), pen);
    final curve = ui.Path()
      ..moveTo(35, 180)
      ..cubicTo(100, 165, 220, 25, 385, 35);
    canvas.drawPath(curve, pen);
    final picture = recorder.endRecording();
    final image = await picture.toImage(420, 220);
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
        .asUint8List();
    image.dispose();
    picture.dispose();
    final diagrams = [png];
    for (var variant = 0; variant < 2; variant++) {
      final record = ui.PictureRecorder();
      final c = ui.Canvas(record);
      c.drawColor(const ui.Color(0xFFF7F8FA), ui.BlendMode.src);
      final p = ui.Paint()
        ..color = const ui.Color(0xFF496C8B)
        ..strokeWidth = 4
        ..style = ui.PaintingStyle.stroke;
      c.drawLine(const ui.Offset(35, 190), const ui.Offset(390, 190), p);
      c.drawLine(const ui.Offset(35, 190), const ui.Offset(35, 20), p);
      if (variant == 0) {
        c.drawPath(
          ui.Path()
            ..moveTo(35, 170)
            ..lineTo(110, 85)
            ..lineTo(185, 155)
            ..lineTo(260, 50)
            ..lineTo(385, 110),
          p,
        );
      } else {
        p.style = ui.PaintingStyle.fill;
        for (var bar = 0; bar < 5; bar++) {
          c.drawRect(
            ui.Rect.fromLTWH(
              55 + bar * 65,
              150.0 - bar * 24,
              35,
              40.0 + bar * 24,
            ),
            p,
          );
        }
      }
      final picture = record.endRecording();
      final image = await picture.toImage(420, 220);
      diagrams.add(
        (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
            .asUint8List(),
      );
      image.dispose();
      picture.dispose();
    }
    final pdf = pw.Document()
      ..addPage(
        pw.Page(
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'DraftAI - Documento de ejemplo',
                style: const pw.TextStyle(fontSize: 22),
              ),
              pw.SizedBox(height: 20),
              pw.Text(
                'Material ficticio para probar el visor PDF, la organizacion y la exportacion de notas.',
              ),
              pw.SizedBox(height: 20),
              pw.Image(pw.MemoryImage(png)),
            ],
          ),
        ),
      );
    final pdfBytes = await pdf.save();
    return {
      _ExampleMedia.diagrams: [
        for (final (index, bytes) in diagrams.indexed)
          PickedFile('figura-$index.png', 'image/png', bytes),
      ],
      _ExampleMedia.pdf: [PickedFile('guia.pdf', 'application/pdf', pdfBytes)],
    };
  }

  @override
  Future<int> clear() => _run(() => _clear('demo_'));

  Future<int> _clear(
    String prefix, {
    List<Attachment> staged = const [],
  }) async {
    final lib = await notes.load();
    final samples = lib.notes
        .where((note) => note.id.startsWith(prefix))
        .toList();
    final candidates = {
      for (final attachment in staged) attachment.id: attachment,
    };
    for (final n in samples) {
      for (final a in n.attachments) {
        candidates[a.id] = a;
      }
      for (final r in await notes.history(n.id)) {
        for (final a in r.note.attachments) {
          candidates[a.id] = a;
        }
      }
      await notes.deletePermanently(n.id);
    }
    final remaining = await notes.load();
    final used = <String>{};
    for (final n in remaining.notes) {
      used.addAll(n.attachments.map((a) => a.id));
      for (final r in await notes.history(n.id)) {
        used.addAll(r.note.attachments.map((a) => a.id));
      }
    }
    for (final a in candidates.values.where((a) => !used.contains(a.id))) {
      await media.delete(a);
    }
    for (final f in lib.folders.where(
      (f) =>
          f.id.startsWith(prefix) &&
          !remaining.notes.any((n) => n.folderId == f.id),
    )) {
      await notes.deleteFolder(f.id);
    }
    return samples.length;
  }
}
