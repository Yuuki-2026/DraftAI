import 'dart:convert';

import 'package:draft_ai/features/ai/data/direct_ai.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/domain/ports.dart';
import 'package:draft_ai/features/notes/presentation/controller.dart';
import 'package:draft_ai/features/notes/presentation/note_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'ai_adapter_test.dart' show IdentityStub;
import 'support/memory_notes.dart';

Note _note() {
  final longText = 'x' * aiTextCharacterLimit;
  final date = DateTime(2026, 10, 16);
  return Note(
    id: 'sistemas',
    folderId: 'courses',
    title: 'Memoria y asignación',
    createdAt: date,
    updatedAt: date,
    plainText:
        'Paginación\nLa dirección 8196 tiene desplazamiento 4.\n'
        'Segmentación\n$longText',
    document: jsonEncode([
      {'insert': '16/10/2026\nPaginación'},
      {
        'insert': '\n',
        'attributes': {'header': 2},
      },
      {'insert': 'La dirección 8196 tiene desplazamiento 4.\n'},
      {'insert': '23/10/2026\nSegmentación'},
      {
        'insert': '\n',
        'attributes': {'header': 2},
      },
      {'insert': '$longText\n'},
    ]),
  );
}

Future<void> _openQuiz(WidgetTester tester, AiService service) async {
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final repo = MemoryNotes();
  addTearDown(repo.close);
  final note = _note();
  repo.notes[note.id] = note;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        notesPort.overrideWithValue(repo),
        aiPort.overrideWithValue(service),
        identityPort.overrideWithValue(IdentityStub()),
        profileVaultPort.overrideWithValue(MemoryProfiles()),
      ],
      child: MaterialApp(
        locale: const Locale('es'),
        supportedLocales: const [Locale('es')],
        localizationsDelegates: const [
          ...GlobalMaterialLocalizations.delegates,
          FlutterQuillLocalizations.delegate,
        ],
        home: NotePage(note: note),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(Icons.more_vert).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Cuestionario'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'El cuestionario valida antes de enviar y repite sin otra llamada',
    (tester) async {
      final requests = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        requests.add(
          jsonDecode(utf8.decode(request.bodyBytes)) as Map<String, dynamic>,
        );
        return http.Response(
          jsonEncode({
            'model': 'gpt-6-luna',
            'choices': [
              {
                'message': {
                  'content': jsonEncode({
                    'questions': [
                      for (var question = 1; question <= 3; question++)
                        {
                          'question': 'Pregunta $question',
                          'options': ['Uno', 'Dos', 'Tres', 'Cuatro'],
                          'answerIndex': 1,
                          'explanation': 'Paso clave del cálculo.',
                        },
                    ],
                  }),
                },
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      addTearDown(client.close);
      await _openQuiz(
        tester,
        DirectAi(
          endpoint: Uri.parse('https://api.openai.com/v1/'),
          apiKey: 'simulada',
          model: 'gpt-6-luna',
          provider: AiProvider.openAi,
          client: client,
        ),
      );
      final generate = find.text('Generar cuestionario');
      expect(requests, isEmpty);
      await tester.tap(generate);
      await tester.pumpAndSettle();
      expect(find.textContaining('La selección supera los'), findsOneWidget);
      expect(requests, isEmpty);

      await tester.tap(find.text('Seleccionar fechas'));
      await tester.pumpAndSettle();
      await tester.tap(generate);
      await tester.pumpAndSettle();
      expect(find.text('Elige al menos una fecha.'), findsOneWidget);
      expect(requests, isEmpty);

      await tester.tap(find.text('Difícil'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seleccionar temas'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Paginación'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(generate);
      await tester.pumpAndSettle();
      expect(requests.length, 1);
      final payload = requests.single;
      expect(payload['reasoning_effort'], 'low');
      final messages = payload['messages'] as List;
      expect(messages.first['content'], contains('razonar en varios pasos'));
      expect(messages.last['content'], contains('8196'));
      expect(messages.last['content'], isNot(contains('Segmentación')));

      for (var index = 0; index < 3; index++) {
        expect(find.byType(OutlinedButton), findsNWidgets(4));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Dos'));
        await tester.pumpAndSettle();
        expect(
          find.text('Paso clave del cálculo.', findRichText: true),
          findsOneWidget,
        );
        await tester.tap(find.text(index == 2 ? 'Ver resultado' : 'Siguiente'));
        await tester.pumpAndSettle();
      }
      expect(find.text('3 / 3'), findsOneWidget);
      await tester.tap(find.text('Intentar de nuevo'));
      await tester.pumpAndSettle();
      expect(find.text('Pregunta 1', findRichText: true), findsOneWidget);
      expect(requests.length, 1);
    },
  );
}
