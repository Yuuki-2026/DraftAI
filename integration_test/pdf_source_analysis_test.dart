import 'dart:convert';

import 'package:draft_ai/features/ai/data/direct_ai.dart';
import 'package:draft_ai/features/capture/data/android_pdf_source.dart';
import 'package:draft_ai/features/capture/data/file_validation.dart';
import 'package:draft_ai/features/notes/domain/entities.dart';
import 'package:draft_ai/features/notes/domain/ports.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pdf/widgets.dart' as pw;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android renderiza dos páginas y deja el PDF como una fuente', (
    _,
  ) async {
    final pdf = pw.Document();
    for (final text in [
      'Memoria virtual y paginacion',
      'Pagina y marco fisico',
      'Contenido fuera del alcance',
    ]) {
      pdf.addPage(pw.Page(build: (_) => pw.Text(text)));
    }
    final source = PickedFile('clase.pdf', 'application/pdf', await pdf.save());
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      final body = jsonDecode(utf8.decode(request.bodyBytes)) as Map;
      final content = (body['messages'] as List).last['content'] as List;
      final images = content.where((part) => part['type'] == 'image_url');
      expect(images, hasLength(2));
      expect(content[1]['text'], contains('páginas 1–2 de 3'));
      for (final part in images) {
        final data = part['image_url']['url'] as String;
        expect(
          FileValidation.imageMime(base64Decode(data.split(',').last)),
          'image/png',
        );
      }
      return http.Response(
        jsonEncode({
          'choices': [
            {
              'message': {
                'content': '{"items":[{"sourceIndex":0,"title":"Memoria","academic":true,"readable":true}]}',
              },
            },
          ],
        }),
        200,
      );
    });
    addTearDown(client.close);
    final service = DirectAi(
      endpoint: Uri.parse('https://api.openai.com/v1/'),
      apiKey: 'simulada',
      model: 'gpt-6-luna',
      provider: AiProvider.openAi,
      client: client,
      renderPdf: const AndroidPdfSource().render,
    );
    final result = await service.analyze([source], const Library([], [], []));
    expect(requests, 1);
    expect(result.items.single.sourceIndex, 0);
    expect(result.items.single.partial, isTrue);
    expect(FileValidation.imageMime(source.bytes), isNull);
  });
}
