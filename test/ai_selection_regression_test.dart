import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:draft_ai/core/security/secure_store.dart';
import 'package:draft_ai/features/ai/data/gateway_ai.dart';
import 'package:draft_ai/features/ai/presentation/ai_pages.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/domain/ports.dart';
import 'package:draft_ai/features/notes/presentation/controller.dart';
import 'package:draft_ai/features/notes/presentation/rich_ai_text.dart';

import 'support/memory_notes.dart';

class _SummaryAi extends Fake implements AiService {
  String? input;

  @override
  bool get configured => true;

  @override
  Future<String> transform(String text, AiAction action) async {
    expect(action, AiAction.summarize);
    input = text;
    return '**Resultado**';
  }
}

Future<_SummaryAi> _openSummary(WidgetTester tester, String body) async {
  tester.view.physicalSize = const Size(600, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final repo = MemoryNotes();
  addTearDown(repo.close);
  final now = DateTime.now();
  final note = Note(
    id: 'sample',
    folderId: 'course',
    title: 'Apunte de prueba',
    plainText: body,
    createdAt: now,
    updatedAt: now,
  );
  repo.notes[note.id] = note;
  final service = _SummaryAi();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        notesPort.overrideWithValue(repo),
        aiPort.overrideWithValue(service),
      ],
      child: MaterialApp(
        locale: const Locale('es'),
        supportedLocales: const [Locale('es')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: AiPage(initialNotes: [note]),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return service;
}

Future<void> _generateSummary(WidgetTester tester) async {
  final button = find.text('Generar');
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('El resumen avisa del límite antes de confirmar el envío', (
    tester,
  ) async {
    final service = await _openSummary(tester, 'x' * aiTextCharacterLimit);
    await _generateSummary(tester);
    expect(find.textContaining('La selección supera los'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(service.input, isNull);
  });

  testWidgets('Un rango invertido solo bloquea el modo Fechas', (tester) async {
    final service = await _openSummary(tester, 'Contenido para resumir.');
    await tester.tap(find.text('Seleccionar fechas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Últimos 7 días'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Hasta '));
    await tester.pumpAndSettle();
    final dialog = find.byType(DatePickerDialog);
    final locale = MaterialLocalizations.of(tester.element(dialog));
    await tester.tap(find.byTooltip(locale.inputDateModeButtonLabel));
    await tester.pumpAndSettle();
    final earlier = DateTime.now().subtract(const Duration(days: 10));
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextFormField)),
      locale.formatCompactDate(earlier),
    );
    await tester.tap(find.text(locale.okButtonLabel));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    await _generateSummary(tester);
    expect(
      find.text('La fecha inicial debe ser anterior a la fecha final.'),
      findsOneWidget,
    );
    expect(service.input, isNull);

    await tester.tap(find.text('Seleccionar temas'));
    await tester.pumpAndSettle();
    await _generateSummary(tester);
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    expect(service.input, contains('Contenido para resumir.'));
  });

  test('an endpoint without a pairing token is not an AI connection; expired tokens are ignored', () async {
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response('{}', 401);
    });
    final secure = MemorySecureStore();
    secure.values['test_ai_endpoint'] = 'https://example.test/';
    final service = GatewayAi(secure, client, MemoryProfiles());
    await service.loadProfile();
    expect(service.configured, false);
    secure.values['test_ai_device_token'] = 'a' * 64;
    secure.values['test_ai_expires'] = '1';
    await service.loadProfile();
    expect(service.configured, false);
    expect(requests, 0);
    client.close();
  });
  testWidgets(
    'date mode keeps note selection and sends no unselected note to external context',
    (tester) async {
      tester.view.physicalSize = const Size(600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = MemoryNotes();
      Note make(String id, String title, String body) => Note(
        id: id,
        folderId: 'f',
        title: title,
        plainText: body,
        createdAt: DateTime(2026, 10, 15),
        updatedAt: DateTime(2026, 10, 15),
      );
      final chosen = make('a', 'Sistemas operativos', 'PAGINACION_ELEGIDA');
      repo.notes['a'] = chosen;
      repo.notes['b'] = make('b', 'Otra asignatura', 'CONTENIDO_NO_ELEGIDO');
      final client = MockClient((_) async => http.Response('{}', 401));
      final service = GatewayAi(MemorySecureStore(), client, MemoryProfiles());
      await service.loadProfile();
      addTearDown(repo.close);
      addTearDown(client.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notesPort.overrideWithValue(repo),
            aiPort.overrideWithValue(service),
          ],
          child: MaterialApp(
            locale: const Locale('es'),
            supportedLocales: const [Locale('es')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: AiPage(initialNotes: [chosen]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('IA conectada'), findsNothing);
      await tester.tap(find.text('IA externa'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seleccionar fechas'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Preparar contexto'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preparar contexto'));
      await tester.pumpAndSettle();
      final result = tester.widget<RichAiText>(find.byType(RichAiText)).text;
      expect(result, contains('PAGINACION_ELEGIDA'));
      expect(result, isNot(contains('CONTENIDO_NO_ELEGIDO')));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );
}
