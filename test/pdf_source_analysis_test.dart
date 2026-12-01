import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:draft_ai/features/ai/data/direct_ai.dart';
import 'package:draft_ai/features/capture/domain/source_analysis_limits.dart';
import 'package:draft_ai/features/capture/presentation/source_review.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/domain/ports.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _library = Library([], [], []);

PickedFile _file(String name, String mime) =>
    PickedFile(name, mime, Uint8List.fromList(utf8.encode(name)));

DirectAi _ai(http.Client client, PdfSourceRenderer renderer) => DirectAi(
  endpoint: Uri.parse('https://api.openai.com/v1/'),
  apiKey: 'simulada',
  model: 'gpt-6-luna',
  provider: AiProvider.openAi,
  client: client,
  renderPdf: renderer,
);

void main() {
  test('Agrupa PDF e imágenes con un máximo de cinco elementos visuales', () {
    final pdf1 = _file('uno.pdf', 'application/pdf');
    final pdf2 = _file('dos.pdf', 'application/pdf');
    final image1 = _file('uno.png', 'image/png');
    final image2 = _file('dos.png', 'image/png');
    final text = _file('apunte.txt', 'text/plain');
    expect(sourceGroups([pdf1, pdf2, image1, image2, text]), [
      [pdf1, pdf2, image1],
      [image2, text],
    ]);
  });

  test(
    'El PDF envía páginas con un índice y marca la lectura parcial',
    () async {
      final pdf = _file('clase.pdf', 'application/pdf');
      final text = _file('apunte.md', 'text/plain');
      final images = [
        Uint8List.fromList([10]),
        Uint8List.fromList([20]),
      ];
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        final body = jsonDecode(utf8.decode(request.bodyBytes)) as Map;
        final input = (body['messages'] as List).last['content'] as List;
        final imageUrls = input.where((part) => part['type'] == 'image_url');
        expect(imageUrls.map((part) => part['image_url']['url']), [
          'data:image/png;base64,Cg==',
          'data:image/png;base64,FA==',
        ]);
        expect(input[1]['text'], contains('Fuente 0: clase.pdf'));
        expect(input[1]['text'], contains('páginas 1–2 de 4'));
        expect(input.last['text'], contains('Fuente 1 (apunte.md)'));
        final response = {
          'items': [
            {'sourceIndex': 0, 'text': 'PDF', 'partial': false},
            {'sourceIndex': 1, 'text': 'Apunte', 'partial': false},
          ],
        };
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {'content': jsonEncode(response)},
              },
            ],
          }),
          200,
        );
      });
      addTearDown(client.close);
      final service = _ai(client, (file, bytes, checkActive) async {
        expect(file, same(pdf));
        expect(bytes, SourceAnalysisLimits.requestBytes - text.bytes.length);
        checkActive();
        return (pages: images, total: 4);
      });
      final result = await service.analyze([pdf, text], _library);
      expect(calls, 1);
      expect(result.items.map((item) => item.partial), [true, false]);
      expect(
        SourceDraft.forBatch([pdf, text], result, _library).first.file,
        same(pdf),
      );
    },
  );

  test('Cancelar durante el renderizado evita la solicitud', () async {
    final rendering = Completer<PdfSourcePages>();
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return http.Response('{}', 500);
    });
    addTearDown(client.close);
    final service = _ai(client, (_, _, _) => rendering.future);
    final batch = service.analyze([
      _file('clase.pdf', 'application/pdf'),
    ], _library);
    final check = expectLater(
      batch,
      throwsA(
        isA<AppFailure>().having(
          (error) => error.message,
          'message',
          contains('Operación cancelada'),
        ),
      ),
    );
    service.cancel();
    rendering.complete((
      pages: [
        Uint8List.fromList([1]),
      ],
      total: 1,
    ));
    await check;
    expect(calls, 0);
  });
}
