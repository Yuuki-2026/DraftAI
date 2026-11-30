import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:draft_ai/core/security/secure_store.dart';
import 'package:draft_ai/features/auth/data/profile_vaults.dart';
import 'package:draft_ai/features/export/data/document_export.dart';
import 'package:draft_ai/features/export/data/local_backup_import.dart';
import 'package:draft_ai/features/notes/data/local/database.dart'
    show AppDatabase;
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/domain/note_document.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final _date = DateTime.utc(2026, 11, 28);
const _folder = Folder('folder', 'Física', 0xff8899aa);
const _category = Category('category', 'folder', 'Mecánica');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late ProfileVaultManager profiles;
  late LocalBackupImport importer;
  late Set<AppDatabase> databases;

  Future<void> activate(String owner) async {
    await profiles.activate(owner);
    databases.add(profiles.activeNotes.db);
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('draftai_zip_restore');
    databases = {};
    var id = 0;
    profiles = ProfileVaultManager(
      root: root,
      cache: root,
      secure: MemorySecureStore(),
      newId: () => 'import_${id++}',
    );
    importer = LocalBackupImport(profiles);
    addTearDown(() async {
      for (final database in databases) {
        await database.close();
      }
      await root.delete(recursive: true);
    });
    await activate(guestOwnerId);
  });

  Future<({Uint8List zip, Attachment image, Attachment text, Uint8List bytes})>
  exampleZip() async {
    final media = profiles.activeMedia;
    final bytes = (await rootBundle.load('assets/images/logo.png')).buffer
        .asUint8List();
    final image = await media.store(
      PickedFile('figura.png', 'image/png', bytes),
    );
    final text = await media.store(
      PickedFile(
        'conceptos.txt',
        'text/plain',
        Uint8List.fromList(utf8.encode('Fuerza y masa')),
      ),
    );
    final note = Note(
      id: 'note',
      folderId: _folder.id,
      categoryId: _category.id,
      title: 'Segunda ley de Newton',
      topic: 'Movimiento',
      tags: const ['Examen', 'Fórmulas'],
      plainText: 'F = m a',
      document: jsonEncode([
        {'insert': 'F = m a\n'},
        {
          'insert': {
            NoteDocument.mediaKey: NoteDocument.mediaData(
              image.id,
              width: .45,
              alignment: 'right',
            ),
          },
        },
        {'insert': '\n'},
      ]),
      summary: 'La aceleración es proporcional a la fuerza neta.',
      summaryModel: 'test-model',
      attachments: [image, text],
      createdAt: _date,
      updatedAt: _date,
    );
    final deleted = note.copyWith(
      id: 'deleted',
      attachments: [],
      document: '',
      deletedAt: _date,
    );
    final zip = await DocumentExport(
      media,
      root,
    ).buildBackup(Library([_folder], [_category], [note, deleted]));
    return (zip: zip, image: image, text: text, bytes: bytes);
  }

  test('recupera ZIP de DraftAI con apuntes, imagen y papelera en el perfil activo', () async {
    final sample = await exampleZip();
    final guest = profiles.activeNotes;
    await guest.saveFolder(_folder);
    await activate('account');
    const existingFolder = Folder('folder', 'FÍSICA', 0xff000000);
    final notes = profiles.activeNotes;
    await notes.saveFolder(existingFolder);
    await notes.save(
      Note(
        id: 'note',
        folderId: existingFolder.id,
        title: 'Mi apunte',
        createdAt: _date,
        updatedAt: _date,
      ),
    );

    final preview = await importer.prepare(
      'DraftAI-copia.zip',
      Stream.value(sample.zip),
    );
    expect(preview.counts, (folders: 1, notes: 2, attachments: 2));
    expect((await notes.load()).notes.single.title, 'Mi apunte');
    await preview.restore();
    final library = await notes.load();
    expect(
      library.folders.map((folder) => folder.name),
      unorderedEquals(['FÍSICA', 'Física (2)']),
    );
    final recovered = library.active.singleWhere((note) => note.id != 'note');
    expect(
      library.active.singleWhere((note) => note.id == 'note').title,
      'Mi apunte',
    );
    final folder = library.folders.singleWhere(
      (folder) => folder.id == recovered.folderId,
    );
    expect(folder.color, _folder.color);
    expect(library.categories.single.id, recovered.categoryId);
    expect(library.categories.single.folderId, folder.id);
    expect(recovered.createdAt, _date);
    expect(recovered.topic, 'Movimiento');
    expect(recovered.tags, ['Examen', 'Fórmulas']);
    expect(recovered.summaryModel, 'test-model');
    expect(library.trash.single.deletedAt, _date);
    final image = recovered.attachments.first;
    final embed = NoteDocument.delta(
      recovered,
    )[1]['insert'][NoteDocument.mediaKey];
    expect(NoteDocument.mediaId(embed), image.id);
    expect(NoteDocument.mediaWidth(embed), .45);
    expect(NoteDocument.mediaAlignment(embed), 'right');
    expect(image.id, isNot(sample.image.id));
    expect(await profiles.activeMedia.read(image), sample.bytes);
    final encrypted = File(
      '${profiles.activeMedia.directory.path}/${image.id}.bin',
    );
    expect(await encrypted.readAsBytes(), isNot(sample.bytes));
    expect((await guest.load()).notes, isEmpty);
  });

  test(
    'rechaza entradas ajenas a la copia y referencias a adjuntos ausentes',
    () async {
      final sample = await exampleZip();
      final entries = ZipDecoder().decodeBytes(sample.zip);
      final unrelated = Archive()
        ..add(ArchiveFile.bytes('fuera.txt', utf8.encode('ajeno')));
      final missing = Archive();
      for (final entry in entries) {
        unrelated.add(entry);
        if (entry.name != 'attachments/${sample.image.id}') missing.add(entry);
      }
      for (final invalid in [unrelated, missing]) {
        final zip = Uint8List.fromList(ZipEncoder().encode(invalid));
        await expectLater(
          importer.prepare('copia.zip', Stream.value(zip)),
          throwsA(isA<AppFailure>()),
        );
      }
      expect((await profiles.activeNotes.load()).folders, isEmpty);
    },
  );

  test(
    'retira los adjuntos ya escritos si un archivo de la copia es inválido',
    () async {
      final sample = await exampleZip();
      final modified = Archive();
      for (final file in ZipDecoder().decodeBytes(sample.zip)) {
        modified.add(
          file.name == 'attachments/${sample.text.id}'
              ? ArchiveFile.bytes(file.name, Uint8List.fromList([0, 0, 0]))
              : file,
        );
      }
      await activate('account');
      await profiles.activeNotes.saveFolder(_folder);
      final zip = Uint8List.fromList(ZipEncoder().encode(modified));
      final preview = await importer.prepare('copia.zip', Stream.value(zip));
      await expectLater(preview.restore(), throwsA(isA<AppFailure>()));
      expect((await profiles.activeNotes.load()).folders.single.id, _folder.id);
      expect(await profiles.activeMedia.storageBytes(), 0);
    },
  );

  test('pide seleccionar la copia de nuevo si se cambió de perfil', () async {
    final sample = await exampleZip();
    final preview = await importer.prepare(
      'copia.zip',
      Stream.value(sample.zip),
    );
    await activate('account');
    await expectLater(preview.restore(), throwsA(isA<AppFailure>()));
    expect((await profiles.activeNotes.load()).folders, isEmpty);
    expect(await profiles.activeMedia.storageBytes(), 0);
  });
}
