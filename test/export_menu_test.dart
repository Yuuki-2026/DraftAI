import 'package:draft_ai/features/export/presentation/export_preview_page.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/domain/ports.dart';
import 'package:draft_ai/features/notes/presentation/controller.dart';
import 'package:draft_ai/features/notes/presentation/note_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _ExportRecorder extends Fake implements ExportService {
  final formats = <ExportFormat>[];

  @override
  Future<void> export(List<Note> notes, ExportFormat format) async {
    formats.add(format);
  }
}

void main() {
  testWidgets('La vista previa aplica una sola vez el índice de destino', (
    tester,
  ) async {
    final date = DateTime.utc(2026, 12, 3);
    final note = Note(
      id: 'preview',
      folderId: 'folder',
      title: 'Nota',
      plainText: 'Primer bloque\nSegundo bloque\nTercer bloque',
      createdAt: date,
      updatedAt: date,
    );
    ExportRequest? request;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  request = await Navigator.of(context).push<ExportRequest>(
                    MaterialPageRoute(
                      builder: (_) => ExportPreviewPage(
                        notes: [note],
                        format: ExportFormat.pdf,
                      ),
                    ),
                  );
                },
                child: const Text('Abrir vista previa'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir vista previa'));
    await tester.pumpAndSettle();
    final list = find.byType(ReorderableListView);
    expect(tester.widget<ReorderableListView>(list).itemCount, 3);
    tester.widget<ReorderableListView>(list).onReorderItem!(0, 2);
    await tester.pumpAndSettle();
    final finish = find.descendant(
      of: find.byType(ExportPreviewPage),
      matching: find.byType(FilledButton),
    );
    await tester.tap(finish);
    await tester.pumpAndSettle();
    expect(request?.options.partOrder[note.id], [1, 2, 0]);
  });

  for (final language in ['es', 'en']) {
    testWidgets('Compartir archivo muestra la extensión elegida ($language)', (
      tester,
    ) async {
      final exporter = _ExportRecorder();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [exportPort.overrideWithValue(exporter)],
          child: MaterialApp(
            locale: Locale(language),
            supportedLocales: const [Locale('es'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: TextButton(
                  onPressed: () => exportMenu(context, ref, const []),
                  child: const Text('Abrir exportación'),
                ),
              ),
            ),
          ),
        ),
      );

      final spanish = language == 'es';
      final open = find.text('Abrir exportación');
      await tester.tap(open);
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      final title = find.text(spanish ? 'Exportar como:' : 'Export as:');
      expect(title, findsOneWidget);
      expect(
        find.text(spanish ? 'ACCIÓN RÁPIDA' : 'QUICK ACTION'),
        findsNothing,
      );
      expect(
        tester.getTopLeft(title).dy - tester.getTopLeft(sheet).dy,
        lessThan(48),
      );
      for (final extension in ['.pdf', '.docx', '.txt', '.md']) {
        expect(find.text(extension), findsOneWidget);
      }
      await tester.tap(find.byTooltip(spanish ? 'Cerrar' : 'Close'));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);

      await tester.tap(open);
      await tester.pumpAndSettle();
      await tester.tap(find.text(spanish ? 'Cancelar' : 'Cancel'));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);

      for (final (extension, other, format) in [
        ('.txt', '.md', ExportFormat.text),
        ('.md', '.txt', ExportFormat.markdown),
      ]) {
        await tester.tap(open);
        await tester.pumpAndSettle();
        await tester.tap(find.text(extension));
        await tester.pumpAndSettle();

        expect(find.textContaining(extension), findsOneWidget);
        expect(find.textContaining(other), findsNothing);
        expect(
          find.text(
            spanish
                ? 'Crear un archivo $extension'
                : 'Create a $extension file',
          ),
          findsOneWidget,
        );
        await tester.tap(
          find.text(spanish ? 'Compartir archivo' : 'Share file'),
        );
        await tester.pumpAndSettle();
        expect(exporter.formats.last, format);
      }
    });
  }
}
