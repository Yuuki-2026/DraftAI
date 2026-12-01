import 'package:draft_ai/features/notes/data/example_library.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/domain/note_sections.dart';
import 'package:draft_ai/features/notes/domain/ports.dart';
import 'package:draft_ai/features/notes/domain/use_cases.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_notes.dart';

class _MemoryMedia extends Fake implements MediaRepository {
  final files = <String, PickedFile>{};
  int _next = 0;

  @override
  Future<Attachment> store(PickedFile file) async {
    final id = 'media-${_next++}';
    files[id] = file;
    return Attachment(id, file.name, file.mime);
  }

  @override
  Future<void> delete(Attachment attachment) async {
    files.remove(attachment.id);
  }
}

class _FailingNotes extends MemoryNotes {
  bool failNextWithAttachments = true;

  @override
  Future<void> save(Note n, {String reason = 'Edición'}) async {
    if (failNextWithAttachments && n.attachments.isNotEmpty) {
      failNextWithAttachments = false;
      throw const AppFailure('Falló el guardado');
    }
    await super.save(n, reason: reason);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('la carga mantiene los nombres, temas y fechas de cada curso', () async {
    final notes = MemoryNotes();
    addTearDown(notes.close);
    final media = _MemoryMedia();
    var nextId = 0;
    final examples = ExampleLibrary(notes, media, () => '${nextId++}');
    const personalFolder = Folder('personal', 'Personal', 0xffffffff);
    final personalNote = Note(
      id: 'mio',
      folderId: personalFolder.id,
      title: 'Mi apunte',
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 1),
    );
    await notes.saveFolder(personalFolder);
    await notes.save(personalNote);

    expect(await examples.load(), 15);
    final loaded = await notes.load();
    final courses = loaded.folders.where(
      (folder) => folder.id != personalFolder.id,
    );
    expect(courses.map((folder) => folder.name), [
      'Sistemas Operativos',
      'Ingeniería Económica',
      'Gestión Estratégica de TI (GETI)',
      'Desarrollo de Software II',
      'Arquitectura Empresarial',
    ]);
    for (final folder in courses) {
      final units = loaded.notes.where((note) => note.folderId == folder.id);
      expect(units.map((note) => note.title), [
        'Unidad 1',
        'Unidad 2',
        'Unidad 3',
      ]);
      for (final note in units) {
        final sections = NoteSections.read(note);
        expect(sections.length, greaterThanOrEqualTo(3));
        expect(sections.first.date, DateUtilsForSamples.day(note.createdAt));
        expect(sections.last.date, DateUtilsForSamples.day(note.updatedAt));
      }
    }
    final processes = NoteFilter.apply(
      loaded.notes,
      query: 'semaforos posix',
      mode: 'Tema',
    ).single;
    expect(processes.title, 'Unidad 2');
    final selection = NoteSections.select(
      processes,
      from: DateTime(2026, 9, 22),
      until: DateTime(2026, 9, 22),
    );
    expect(selection?.plainText, contains('Semáforos POSIX'));
    expect(selection?.plainText, isNot(contains('Productor-consumidor')));
    expect(
      NoteFilter.apply(
        loaded.notes,
        from: DateTime(2026, 8, 1),
        until: DateTime(2026, 8, 1),
      ).single.title,
      'Unidad 1',
    );
    expect(
      DateUtilsForSamples.day(NoteFilter.apply(loaded.notes).first.updatedAt),
      DateTime(2026, 11, 30),
    );
    expect(
      media.files.values.where((file) => file.mime == 'image/png'),
      hasLength(3),
    );
    expect(
      media.files.values.where((file) => file.mime == 'application/pdf'),
      hasLength(1),
    );
    await expectLater(examples.load(), throwsA(isA<AppFailure>()));
    expect(await examples.clear(), 15);
    expect((await notes.load()).notes, [personalNote]);
    expect((await notes.load()).folders, [personalFolder]);
    expect(media.files, isEmpty);
    expect(await examples.load(), 15);
  });

  test('si un guardado falla, se puede volver a cargar sin restos', () async {
    final notes = _FailingNotes();
    addTearDown(notes.close);
    final media = _MemoryMedia();
    final examples = ExampleLibrary(notes, media, () => 'sample');

    await expectLater(examples.load(), throwsA(isA<AppFailure>()));
    expect((await notes.load()).notes, isEmpty);
    expect((await notes.load()).folders, isEmpty);
    expect(media.files, isEmpty);
    expect(await examples.load(), 15);
  });
}

abstract final class DateUtilsForSamples {
  static DateTime day(DateTime value) {
    final local = value.toLocal();
    return DateTime(local.year, local.month, local.day);
  }
}
