import 'dart:convert';

import '../../notes/domain/entities.dart';
import '../../notes/domain/folder_names.dart';
import '../../notes/domain/ports.dart';

class SourceDraft {
  final PickedFile file;
  final AnalysisProposal? proposal;
  String? folderId, noteId;
  String folderName, noteTitle, text, summary;
  bool include, saved = false;
  SourceDraft(this.file, this.proposal, Library lib)
    : folderName = proposal == null ? 'Mis apuntes' : '',
      noteTitle = proposal == null ? 'Nuevo apunte' : '',
      text = proposal?.text ?? '',
      summary = proposal?.summary ?? '',
      include = proposal == null {
    final suggestion = proposal;
    if (suggestion == null) return;
    if (!suggestion.academic || !suggestion.readable) {
      summary = '';
      return;
    }

    final activeNotes = lib.active;
    final note = activeNotes
        .where((n) => n.id == suggestion.noteId)
        .firstOrNull;
    final name = FolderNames.key(suggestion.folderName);
    final folder =
        lib.folders.where((f) => f.id == suggestion.folderId).firstOrNull ??
        lib.folders.where((f) => FolderNames.key(f.name) == name).firstOrNull ??
        (suggestion.folderId.isEmpty && name.isEmpty && note != null
            ? lib.folders.where((f) => f.id == note.folderId).firstOrNull
            : null);
    if (folder == null) {
      noteTitle = suggestion.title.trim();
      return;
    }
    folderId = folder.id;
    folderName = folder.name;
    if (note != null && note.folderId == folder.id) {
      noteId = note.id;
      noteTitle = note.title;
    } else if (suggestion.noteId.isEmpty &&
        suggestion.noteTitle.trim().isNotEmpty) {
      final title = suggestion.noteTitle.trim().toLowerCase();
      final matches = activeNotes
          .where(
            (item) =>
                item.folderId == folder.id &&
                item.title.trim().toLowerCase() == title,
          )
          .take(2)
          .toList();
      if (matches.length == 1) {
        noteId = matches.single.id;
        noteTitle = matches.single.title;
      }
    }
    include = hasDestination;
  }

  static List<SourceDraft> forBatch(
    List<PickedFile> files,
    AnalysisProposal result,
    Library library,
  ) {
    final items = result.items.isEmpty ? [result] : result.items;
    if (items.length != files.length) {
      throw const AppFailure('Falta un resultado por fuente.');
    }
    final byIndex = {for (final item in items) item.sourceIndex: item};
    if (byIndex.length != files.length ||
        !files.indexed.every((entry) => byIndex.containsKey(entry.$1))) {
      throw const AppFailure('La IA devolvió índices de fuentes no válidos.');
    }
    return [
      for (final (index, file) in files.indexed)
        SourceDraft(file, byIndex[index]!, library),
    ];
  }

  factory SourceDraft.manual(PickedFile file, Library lib) {
    final draft = SourceDraft(file, null, lib);
    draft.folderId = lib.folders.firstOrNull?.id;
    draft.folderName = lib.folders.firstOrNull?.name ?? 'Mis apuntes';
    if (file.mime.startsWith('text/')) draft.text = utf8.decode(file.bytes);
    return draft;
  }
  SourceDraft.clone(SourceDraft other)
    : file = other.file,
      proposal = other.proposal,
      folderId = other.folderId,
      noteId = other.noteId,
      folderName = other.folderName,
      noteTitle = other.noteTitle,
      text = other.text,
      summary = other.summary,
      include = other.include {
    saved = other.saved;
  }
  void applyDestination(SourceDraft other) {
    folderId = other.folderId;
    noteId = other.noteId;
    folderName = other.folderName;
    noteTitle = other.noteTitle;
  }

  void apply(SourceDraft other) {
    applyDestination(other);
    text = other.text;
    summary = other.summary;
    include = other.include;
  }

  bool get hasDestination =>
      (folderId != null || folderName.trim().isNotEmpty) &&
      (noteId != null || noteTitle.trim().isNotEmpty);

  String get destinationFolderName =>
      folderName.trim().isEmpty ? 'Mis apuntes' : folderName.trim();

  String get destinationNoteTitle =>
      noteTitle.trim().isEmpty ? 'Nuevo apunte' : noteTitle.trim();

  String? resolveDestinationFolderId(Library library) {
    if (folderId != null) return folderId;
    final name = FolderNames.key(destinationFolderName);
    return library.folders
        .where((folder) => FolderNames.key(folder.name) == name)
        .firstOrNull
        ?.id;
  }

  Note? findDestinationNote(
    Iterable<Note> activeNotes,
    String? destinationFolderId,
  ) {
    final title = destinationNoteTitle.toLowerCase();
    return activeNotes
        .where(
          (note) =>
              note.folderId == destinationFolderId &&
              (noteId != null
                  ? note.id == noteId
                  : note.title.toLowerCase() == title),
        )
        .firstOrNull;
  }

  String get model => proposal?.model ?? '';
}
