import 'dart:typed_data';

import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException, PlatformException;

import '../../notes/domain/entities.dart';
import '../domain/source_analysis_limits.dart';
import 'file_validation.dart';

class AndroidPdfSource {
  static const _channel = MethodChannel('draftai/pdf');
  static const _invalid = AppFailure(
    'El PDF está dañado, protegido o no es compatible.',
  );
  static const _width = 1200;

  const AndroidPdfSource();

  Future<PdfSourcePages> render(
    PickedFile file,
    int remainingBytes,
    void Function() checkActive,
  ) async {
    FileValidation.validate(file);
    checkActive();
    try {
      final total = await _channel.invokeMethod<int>('info', {
        'bytes': file.bytes,
      });
      if (total == null || total <= 0) throw _invalid;
      final pages = <Uint8List>[];
      var available = remainingBytes;
      for (
        var page = 0;
        page < total && page < SourceAnalysisLimits.pdfPages;
        page++
      ) {
        checkActive();
        if (available <= 0) break;
        final image = await _channel.invokeMethod<Uint8List>('render', {
          'bytes': file.bytes,
          'page': page,
          'width': _width,
        });
        checkActive();
        if (image == null || FileValidation.imageMime(image) != 'image/png') {
          throw _invalid;
        }
        if (image.length > available) break;
        pages.add(image);
        available -= image.length;
      }
      if (pages.isEmpty) {
        throw const AppFailure(SourceAnalysisLimits.sizeMessage);
      }
      return (pages: pages, total: total);
    } on PlatformException {
      throw _invalid;
    } on MissingPluginException {
      throw _invalid;
    }
  }
}
