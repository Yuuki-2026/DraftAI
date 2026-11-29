import 'dart:io';
import 'dart:typed_data' show BytesBuilder, Uint8List;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:path/path.dart' as p;

import '../../auth/data/profile_vaults.dart';
import '../../capture/data/local_media_repository.dart';
import '../../notes/data/local_notes_repository.dart';
import '../../notes/domain/entities.dart';
import '../../notes/domain/folder_names.dart';
import '../../notes/domain/note_document.dart';
import '../../notes/domain/ports.dart';
import 'zip_backup.dart';

class LocalBackupImport implements BackupImportService {
  final ProfileVaultManager profiles;
  LocalBackupImport(this.profiles);

  @override
  Future<PreparedBackup?> pickBackup() async {
    final owner = profiles.activeOwnerId;
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['zip'],
      );
      if (file == null) return null;
      try {
        final size = file.lengthSync();
        if (size != null && size > ZipBackup.maxZipBytes) {
          throw ZipBackup.zipSizeLimit;
        }
        return await _prepare(owner, file.name, file.readAsByteStream());
      } finally {
        await _removeAndroidPickerCopy(file.path);
      }
    } on AppFailure {
      rethrow;
    } catch (_) {
      throw const AppFailure('No se pudo abrir el archivo ZIP.');
    }
  }

  Future<void> _removeAndroidPickerCopy(String? path) async {
    if (!Platform.isAndroid || path == null) return;
    try {
      final directory = Directory(p.join(profiles.cache.path, 'file_picker'));
      final cachePath = await directory.resolveSymbolicLinks();
      final file = File(await File(path).resolveSymbolicLinks());
      if (p.isWithin(cachePath, file.path)) await file.delete();
    } on FileSystemException {
      // Android can reclaim the temporary picker copy later.
    }
  }

  Future<PreparedBackup> prepare(String name, Stream<Uint8List> input) =>
      _prepare(profiles.activeOwnerId, name, input);

  Future<PreparedBackup> _prepare(
    String owner,
    String name,
    Stream<Uint8List> input,
  ) async {
    if (!name.toLowerCase().endsWith('.zip')) throw ZipBackup.invalid;
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in input) {
      if (bytes.length + chunk.length > ZipBackup.maxZipBytes) {
        throw ZipBackup.zipSizeLimit;
      }
      bytes.add(chunk);
    }
    final backup = await compute(ZipBackup.read, bytes.takeBytes());
    return _PreparedLocalBackup(backup, profiles, owner);
  }
}

class _PreparedLocalBackup implements PreparedBackup {
  final ZipBackup backup;
  final ProfileVaultManager profiles;
  final String owner;

  _PreparedLocalBackup(this.backup, this.profiles, this.owner);

  @override
  ({int folders, int notes, int attachments}) get counts => (
    folders: backup.library.folders.length,
    notes: backup.library.notes.length,
    attachments: backup.attachments.length,
  );

  @override
  Future<void> restore() async {
    if (profiles.activeOwnerId != owner) {
      throw const AppFailure('Cambió el perfil. Selecciona la copia de nuevo.');
    }
    final notes = profiles.activeNotes;
    final media = profiles.activeMedia;
    final stored = <String, Attachment>{};
    try {
      await _restoreAttachments(media, stored);
      await notes.db.transaction(
        () => _restoreLibrary(notes, media.newId, stored),
      );
    } catch (error) {
      for (final attachment in stored.values) {
        try {
          await media.delete(attachment);
        } catch (_) {
          // Continue removing the other staged attachments.
        }
      }
      if (error is AppFailure) rethrow;
      throw const AppFailure('No se pudo importar la copia local.');
    }
  }

  Future<void> _restoreAttachments(
    LocalMediaRepository media,
    Map<String, Attachment> stored,
  ) async {
    for (final source in backup.attachments.values) {
      final bytes = backup.readAttachment(source.id);
      final candidate = Attachment(media.newId(), source.name, source.mime);
      // Track the new path before writing in case a write only partly succeeds.
      stored[source.id] = candidate;
      stored[source.id] = await media.storeWithId(
        PickedFile(source.name, source.mime, bytes),
        candidate.id,
      );
    }
  }

  Future<void> _restoreLibrary(
    LocalNotesRepository notes,
    String Function() newId,
    Map<String, Attachment> attachments,
  ) async {
    final existing = await notes.load();
    final folderNames = existing.folders.map((folder) => folder.name).toList();
    final folderIds = <String, String>{};
    for (final folder in backup.library.folders) {
      final id = newId();
      final name = FolderNames.available(folder.name.trim(), folderNames);
      await notes.saveFolder(Folder(id, name, folder.color));
      folderNames.add(name);
      folderIds[folder.id] = id;
    }

    final categoryIds = <String, String>{};
    for (final category in backup.library.categories) {
      final id = newId();
      await notes.saveCategory(
        Category(id, folderIds[category.folderId]!, category.name),
      );
      categoryIds[category.id] = id;
    }

    for (final note in backup.library.notes) {
      await notes.save(
        _restoreNote(note, newId(), folderIds, categoryIds, attachments),
      );
    }
  }

  Note _restoreNote(
    Note note,
    String id,
    Map<String, String> folderIds,
    Map<String, String> categoryIds,
    Map<String, Attachment> attachments,
  ) {
    final importedAttachments = <Attachment>[];
    final identifiers = <String, String>{};
    for (final source in note.attachments) {
      final attachment = attachments[source.id]!;
      identifiers[source.id] = attachment.id;
      importedAttachments.add(attachment);
    }
    return note.copyWith(
      id: id,
      folderId: folderIds[note.folderId]!,
      categoryId: categoryIds[note.categoryId],
      document: NoteDocument.remapMedia(note.document, identifiers),
      attachments: importedAttachments,
    );
  }
}
