import 'package:draft_ai/core/presentation/design.dart';
import 'package:draft_ai/features/notes/domain/ports.dart';
import 'package:draft_ai/features/notes/presentation/controller.dart';
import 'package:draft_ai/features/settings/presentation/settings_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_notes.dart';

class _Media extends Fake implements MediaRepository {
  @override
  Future<int> storageBytes() async => 0;
}

class _Backup extends Fake implements BackupImportService, PreparedBackup {
  int restorations = 0;

  @override
  ({int folders, int notes, int attachments}) get counts =>
      (folders: 1, notes: 2, attachments: 3);

  @override
  Future<PreparedBackup?> pickBackup() async => this;

  @override
  Future<void> restore() async => restorations++;
}

void main() {
  testWidgets('Almacenamiento muestra la copia antes de importarla', (
    tester,
  ) async {
    final notes = MemoryNotes();
    addTearDown(notes.close);
    final backup = _Backup();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notesPort.overrideWithValue(notes),
          mediaPort.overrideWithValue(_Media()),
          backupImportPort.overrideWithValue(backup),
        ],
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          locale: const Locale('es'),
          supportedLocales: const [Locale('es')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const StoragePage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final importButton = find.widgetWithText(
      OutlinedButton,
      'Importar copia local',
    );
    await tester.ensureVisible(importButton);
    await tester.tap(importButton);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Apuntes 2 · Carpetas 1 · Adjuntos 3'),
      findsOneWidget,
    );
    expect(backup.restorations, 0);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(backup.restorations, 0);
    await tester.tap(importButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    expect(backup.restorations, 1);
    expect(find.text('Copia local importada.'), findsOneWidget);
  });
}
