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
      for (final (extension, other, format) in [
        ('.txt', '.md', ExportFormat.text),
        ('.md', '.txt', ExportFormat.markdown),
      ]) {
        await tester.tap(find.text('Abrir exportación'));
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
