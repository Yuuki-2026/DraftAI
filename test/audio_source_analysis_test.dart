import 'dart:convert';

import 'package:draft_ai/features/ai/data/direct_ai.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/domain/ports.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/audio_fixture.dart';

const _library = Library([], [], []);

PickedFile _recording({Duration duration = const Duration(seconds: 1)}) =>
    PickedFile('clase.wav', 'audio/wav', silentWav(), audioDuration: duration);

DirectAi _provider(
  MockClientHandler handler, {
  AiProvider provider = AiProvider.openAi,
}) {
  final client = MockClient(handler);
  addTearDown(client.close);
  return DirectAi(
    endpoint: Uri.parse('https://api.openai.com/v1/'),
    apiKey: 'simulada',
    model: 'gpt-6-luna',
    provider: provider,
    client: client,
  );
}

http.Response _json(Map<String, Object?> data, {int status = 200}) =>
    http.Response(
      jsonEncode(data),
      status,
      headers: {'content-type': 'application/json'},
    );

void main() {
  test(
    'Transcribe una vez, analiza ese texto y conserva la transcripción',
    () async {
      const transcript = 'La memoria virtual se divide en páginas.';
      final calls = <String>[];
      final ai = _provider((request) async {
        calls.add(request.url.path);
        expect(request.headers['authorization'], 'Bearer simulada');
        if (request.url.path.endsWith('audio/transcriptions')) {
          final multipart = latin1.decode(request.bodyBytes);
          expect(
            request.headers['content-type'],
            startsWith('multipart/form-data'),
          );
          expect(multipart, contains('gpt-transcribe'));
          expect(multipart, contains('clase.wav'));
          expect(multipart, contains('RIFF'));
          return _json({'text': transcript});
        }
        final body = jsonDecode(utf8.decode(request.bodyBytes)) as Map;
        final messages = body['messages'] as List;
        expect(jsonEncode(messages.last), contains(transcript));
        expect(jsonEncode(messages.last), isNot(contains('image_url')));
        return _json({
          'model': 'gpt-6-luna',
          'choices': [
            {
              'message': {
                'content': jsonEncode({
                  'items': [
                    {
                      'sourceIndex': 0,
                      'academic': true,
                      'readable': true,
                      'text': 'Una transcripción incorrecta enviada por el modelo de análisis.',
                      'summary':
                          'La paginación separa la memoria virtual en bloques.',
                    },
                  ],
                }),
              },
            },
          ],
        });
      });
      final result = await ai.analyze([_recording()], _library);
      expect(calls, ['/v1/audio/transcriptions', '/v1/chat/completions']);
      expect(result.items.single.text, transcript);
      expect(result.items.single.summary, contains('paginación'));
      expect(result.items.single.model, 'gpt-transcribe · gpt-6-luna');
    },
  );

  test(
    'Límite, formato y proveedor se validan antes de enviar el audio',
    () async {
      var calls = 0;
      Future<http.Response> unexpected(http.Request _) async {
        calls++;
        throw StateError('Llamada inesperada');
      }

      final ai = _provider(unexpected);
      final recording = _recording();
      for (final batch in [
        [_recording(duration: const Duration(minutes: 6))],
        [recording, recording],
        [
          PickedFile(
            'clase.mp3',
            'audio/mpeg',
            recording.bytes,
            audioDuration: recording.audioDuration,
          ),
        ],
      ]) {
        await expectLater(
          ai.analyze(batch, _library),
          throwsA(isA<AppFailure>()),
        );
      }
      final claude = _provider(unexpected, provider: AiProvider.claude);
      await expectLater(
        claude.analyze([recording], _library),
        throwsA(isA<AppFailure>()),
      );
      expect(calls, 0);
    },
  );

  test('Un permiso de Audio rechazado evita la segunda llamada', () async {
    final calls = <String>[];
    final ai = _provider((request) async {
      calls.add(request.url.path);
      return _json({}, status: 403);
    });
    await expectLater(
      ai.analyze([_recording()], _library),
      throwsA(
        isA<AppFailure>().having(
          (failure) => failure.message,
          'message',
          contains('permiso de Audio'),
        ),
      ),
    );
    expect(calls, ['/v1/audio/transcriptions']);
  });
}
