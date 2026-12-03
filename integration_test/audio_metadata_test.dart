import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/audio_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android lee la duración de un WAV del dispositivo', (_) async {
    final dir = await Directory.systemTemp.createTemp('draftai_audio_test_');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/test.wav';
    await File(path).writeAsBytes(silentWav(), flush: true);
    const channel = MethodChannel('draftai/audio');
    final duration = await channel.invokeMethod<int>('duration', path);
    expect(duration, inInclusiveRange(990, 1010));
    await expectLater(
      channel.invokeMethod<int>('duration', '${dir.path}/missing.wav'),
      throwsA(isA<PlatformException>()),
    );
  }, skip: !Platform.isAndroid);
}
