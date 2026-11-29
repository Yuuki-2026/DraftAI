import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../capture/data/file_validation.dart';
import '../../notes/data/note_mapper.dart';
import '../../notes/domain/entities.dart';
import '../../notes/domain/folder_names.dart';
import '../../notes/domain/note_document.dart';

class ZipBackup {
  static const maxZipBytes = 64 * 1024 * 1024;
  static const zipSizeLimit = AppFailure(
    'El ZIP debe pesar como máximo 64 MB.',
  );
  static const _maxExpandedBytes = 256 * 1024 * 1024;
  static const _maxManifestBytes = 8 * 1024 * 1024;
  static const _maxDirectoryBytes = 1024 * 1024;
  static const _maxEntries = 4096;
  static const _manifest = 'library.json';
  static const _tooLarge = AppFailure(
    'La copia supera el límite de tamaño para importar.',
  );
  static const invalid = AppFailure(
    'La copia local está dañada o no es compatible con DraftAI.',
  );
  static final _id = RegExp(r'^[a-zA-Z0-9_-]{1,128}$');
  static final _unsafeNameCharacters = RegExp(r'[/\\\x00]');

  final Library library;
  final Map<String, Attachment> attachments;
  final Map<String, ZipFileHeader> _entries;

  ZipBackup._(this.library, this.attachments, this._entries);

  static ZipBackup read(Uint8List bytes) {
    try {
      final entries = _index(bytes);
      final manifest = entries.remove(_manifest);
      if (manifest == null) throw invalid;
      final content = jsonDecode(utf8.decode(_readEntry(manifest)));
      if (content is! Map || content['version'] != 1) throw invalid;
      final library = Library(
        (content['folders'] as List)
            .map(
              (f) => Folder(
                f['id'] as String,
                f['name'] as String,
                f['color'] as int,
              ),
            )
            .toList(),
        (content['categories'] as List)
            .map(
              (c) => Category(
                c['id'] as String,
                c['folderId'] as String,
                c['name'] as String,
              ),
            )
            .toList(),
        (content['notes'] as List)
            .map((n) => NoteMapper.decode(jsonEncode(n)))
            .toList(),
      );
      final attachments = _validateLibrary(library, entries);
      if (library.folders.isEmpty) {
        throw const AppFailure('La copia local está vacía.');
      }
      return ZipBackup._(library, attachments, entries);
    } on AppFailure {
      rethrow;
    } catch (_) {
      throw invalid;
    }
  }

  static Map<String, ZipFileHeader> _index(Uint8List bytes) {
    if (bytes.length > maxZipBytes) throw zipSizeLimit;
    // DraftAI writes a single-disk ZIP without a comment. Bound its central
    // directory before the archive parser allocates an object for each entry.
    final endOffset = bytes.length - ZipDirectory.eocdSize;
    if (endOffset < ZipDirectory.zip64EocdLocatorSize) throw invalid;
    final end = ByteData.sublistView(bytes, endOffset);
    const order = Endian.little;
    if (end.getUint32(0, order) != ZipDirectory.eocdSignature) throw invalid;
    final entryCount = end.getUint16(10, order);
    final directorySize = end.getUint32(12, order);
    if (entryCount > _maxEntries || directorySize > _maxDirectoryBytes) {
      throw _tooLarge;
    }
    if (end.getUint32(4, order) != 0 ||
        end.getUint16(8, order) != entryCount ||
        end.getUint16(20, order) != 0 ||
        end.getUint32(16, order) + directorySize != endOffset) {
      throw invalid;
    }
    final trailer = ByteData.sublistView(
      bytes,
      endOffset - ZipDirectory.zip64EocdLocatorSize,
    );
    if (trailer.getUint32(0, order) == ZipDirectory.zip64EocdLocatorSignature) {
      throw invalid;
    }
    final directory = ZipDirectory()..read(InputMemoryStream(bytes));
    if (directory.filePosition != endOffset ||
        directory.fileHeaders.length != entryCount) {
      throw invalid;
    }

    final entries = <String, ZipFileHeader>{};
    var totalSize = 0;
    for (final header in directory.fileHeaders) {
      _validateEntry(header, entries);
      totalSize += header.uncompressedSize;
      if (totalSize > _maxExpandedBytes) throw _tooLarge;
      entries[header.filename] = header;
    }
    return entries;
  }

  static void _validateEntry(
    ZipFileHeader header,
    Map<String, ZipFileHeader> entries,
  ) {
    final name = header.filename;
    final file = header.file;
    final kind = (header.externalFileAttributes >> 16) & 0xf000;
    final validName =
        name == _manifest ||
        (name.startsWith('attachments/') &&
            _id.hasMatch(name.substring('attachments/'.length)));
    if (!validName ||
        entries.containsKey(name) ||
        file == null ||
        file.filename != name ||
        (kind != 0 && kind != 0x8000) ||
        (file.flags & 1) != 0 ||
        (header.generalPurposeBitFlag & 1) != 0 ||
        (header.compressionMethod != ZipFile.zipCompressionStore &&
            header.compressionMethod != ZipFile.zipCompressionDeflate)) {
      throw invalid;
    }
    final limit = name == _manifest
        ? _maxManifestBytes
        : FileValidation.maxBytes;
    if (header.uncompressedSize > limit) throw _tooLarge;
    if (header.uncompressedSize <= 0) throw invalid;
  }

  static Uint8List _readEntry(ZipFileHeader entry) {
    final output = OutputMemoryStream(size: entry.uncompressedSize);
    entry.file!.decompress(output);
    final bytes = output.getBytes();
    if (bytes.length != entry.uncompressedSize ||
        getCrc32(bytes) != entry.crc32) {
      throw invalid;
    }
    return bytes;
  }

  static Map<String, Attachment> _validateLibrary(
    Library library,
    Map<String, ZipFileHeader> entries,
  ) {
    final folders = <String>{};
    for (final folder in library.folders) {
      if (!_id.hasMatch(folder.id) ||
          !folders.add(folder.id) ||
          !_validName(folder.name, FolderNames.maxLength) ||
          folder.color < 0 ||
          folder.color > 0xffffffff) {
        throw invalid;
      }
    }
    final categories = <String, String>{};
    for (final category in library.categories) {
      if (!_id.hasMatch(category.id) ||
          !folders.contains(category.folderId) ||
          categories.containsKey(category.id) ||
          !_validName(category.name, 80)) {
        throw invalid;
      }
      categories[category.id] = category.folderId;
    }

    final noteIds = <String>{};
    final attachments = <String, Attachment>{};
    for (final note in library.notes) {
      if (!_id.hasMatch(note.id) ||
          !noteIds.add(note.id) ||
          !folders.contains(note.folderId) ||
          (note.categoryId != null &&
              categories[note.categoryId] != note.folderId)) {
        throw invalid;
      }
      _validateAttachments(note, entries, attachments);
    }
    if (entries.length != attachments.length) throw invalid;
    return attachments;
  }

  static bool _validName(String name, int maxLength) =>
      name.trim().isNotEmpty && name.length <= maxLength;

  static void _validateAttachments(
    Note note,
    Map<String, ZipFileHeader> entries,
    Map<String, Attachment> attachments,
  ) {
    final identifiers = <String, String>{};
    for (final attachment in note.attachments) {
      final id = attachment.id;
      final previous = attachments[id];
      if (!_id.hasMatch(id) ||
          !entries.containsKey('attachments/$id') ||
          attachment.name.trim().isEmpty ||
          attachment.name.contains(_unsafeNameCharacters) ||
          identifiers.containsKey(id) ||
          (previous != null &&
              (previous.name != attachment.name ||
                  previous.mime != attachment.mime))) {
        throw invalid;
      }
      identifiers[id] = id;
      attachments[id] = attachment;
    }
    NoteDocument.remapMedia(note.document, identifiers);
  }

  Uint8List readAttachment(String id) {
    try {
      return _readEntry(_entries['attachments/$id']!);
    } catch (_) {
      throw invalid;
    }
  }
}
