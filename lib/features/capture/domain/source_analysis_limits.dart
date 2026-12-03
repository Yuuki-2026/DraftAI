import 'dart:typed_data';

import '../../notes/domain/entities.dart';

typedef PdfSourcePages = ({List<Uint8List> pages, int total});
typedef PdfSourceRenderer = Future<PdfSourcePages> Function(
  PickedFile file,
  int remainingBytes,
  void Function() checkActive,
);

abstract final class SourceAnalysisLimits {
  static const sources = 5;
  static const visualInputs = 5;
  static const pdfPages = 2;
  static const maxAudioMinutes = 5;
  static const sourceBytes = 8 * 1024 * 1024;
  static const requestBytes = 10 * 1024 * 1024;
  static const sizeMessage =
      'Reduce el tamaño de las fuentes. Cada solicitud admite hasta 10 MB.';

  static bool isPdf(PickedFile file) => file.mime == 'application/pdf';
  static bool isAudio(PickedFile file) => file.mime.startsWith('audio/');

  static void validateAudio(PickedFile file) {
    final duration = file.audioDuration;
    if (duration == null ||
        duration <= Duration.zero ||
        duration > const Duration(minutes: maxAudioMinutes) ||
        file.bytes.length > sourceBytes) {
      throw const AppFailure(
        'El audio debe durar hasta 5 minutos y pesar hasta 8 MB.',
      );
    }
  }

  static int visualCount(PickedFile file) => isPdf(file)
      ? pdfPages
      : (file.mime.toLowerCase().startsWith('image/') ? 1 : 0);
}
