import 'package:draft_ai/core/presentation/design.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/presentation/controller.dart';
import 'package:draft_ai/features/notes/presentation/library_page.dart';
import 'package:draft_ai/features/notes/presentation/trash_age.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ai_adapter_test.dart' show IdentityStub;
import 'support/memory_notes.dart';

void main() {
  final now = DateTime(2026, 3, 31, 12);
  final februaryEnd = DateTime(2026, 2, 28);
  final cases = [
    (DateTime(2026, 3, 31, 1), now, 'Hoy', 'Today'),
    (DateTime(2026, 3, 30, 23), now, 'Hace 1 día', '1 day ago'),
    (DateTime(2026, 3, 29), now, 'Hace 2 días', '2 days ago'),
    (DateTime(2026, 3, 24), now, 'Hace 1 semana', '1 week ago'),
    (DateTime(2026, 3, 17), now, 'Hace 2 semanas', '2 weeks ago'),
    (
      DateTime(2026, 1, 31),
      DateTime(2026, 2, 27),
      'Hace 3 semanas',
      '3 weeks ago',
    ),
    (DateTime(2026, 1, 31), februaryEnd, 'Hace 1 mes', '1 month ago'),
    (DateTime(2025, 12, 31), now, 'Hace 3 meses', '3 months ago'),
    (
      DateTime(2025, 3, 31),
      DateTime(2026, 3, 30),
      'Hace 11 meses',
      '11 months ago',
    ),
    (DateTime(2024, 2, 29), DateTime(2025, 2, 28), 'Hace 1 año', '1 year ago'),
    (DateTime(2024, 3, 31), now, 'Hace 2 años', '2 years ago'),
    (DateTime(2026, 4, 1), now, 'Hoy', 'Today'),
  ];

  for (final language in ['es', 'en']) {
    testWidgets(
      'Papelera localiza la antigüedad y la muestra una vez ($language)',
      (tester) async {
        tester.view.physicalSize = const Size(520, 720);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final today = DateTime.now();
        final removed = DateTime(today.year - 2, today.month, 1);
        final note = Note(
          id: 'deleted',
          folderId: 'f',
          title: 'Apunte de prueba',
          plainText: 'Contenido del apunte',
          createdAt: removed,
          updatedAt: removed,
          deletedAt: removed.toUtc(),
        );
        final notes = MemoryNotes()
          ..folders['f'] = const Folder('f', 'Carpeta', 0xff88aabb)
          ..notes[note.id] = note;
        addTearDown(notes.close);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              notesPort.overrideWithValue(notes),
              identityPort.overrideWithValue(IdentityStub()),
              profileVaultPort.overrideWithValue(MemoryProfiles()),
            ],
            child: MaterialApp(
              theme: appTheme(Brightness.light),
              locale: Locale(language),
              supportedLocales: const [Locale('es'), Locale('en')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: const LibraryPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final es = language == 'es';
        final context = tester.element(find.byType(LibraryPage));
        for (final (date, reference, spanish, english) in cases) {
          expect(
            trashAgeLabel(context, date.toUtc(), reference),
            es ? spanish : english,
          );
        }

        await tester.tap(find.text(es ? 'Papelera' : 'Trash'));
        await tester.pumpAndSettle();
        expect(find.text(es ? 'Hace 2 años' : '2 years ago'), findsOneWidget);
        expect(find.textContaining(RegExp(r'^\d+ d$')), findsNothing);
        expect(
          find.byTooltip(
            es ? 'Eliminar definitivamente' : 'Delete permanently',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
