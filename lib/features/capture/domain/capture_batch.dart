import '../../notes/domain/entities.dart';
import 'source_analysis_limits.dart';

abstract final class CaptureBatch {
  static const _maxSources = 20;
  static const _maxBytes = 60 * 1024 * 1024;

  static int _size(Iterable<PickedFile> files) =>
      files.fold(0, (total, file) => total + file.bytes.length);

  static bool canAdd(List<PickedFile> files) =>
      files.length < _maxSources && _size(files) < _maxBytes;

  static List<PickedFile> add(
    List<PickedFile> current,
    List<PickedFile> added,
  ) {
    final batch = [...current, ...added];
    if (batch.where(SourceAnalysisLimits.isAudio).length > 1) {
      throw const AppFailure('Añade una sola grabación por lote.');
    }
    if (batch.length > _maxSources) {
      throw const AppFailure('El lote admite hasta 20 fuentes.');
    }
    if (_size(batch) > _maxBytes) {
      throw const AppFailure('Divide el lote: admite hasta 60 MB en total.');
    }
    return batch;
  }
}
