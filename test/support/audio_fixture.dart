import 'dart:typed_data';

Uint8List silentWav() {
  const sampleRate = 8000;
  const bytesPerSample = 2;
  const dataSize = sampleRate * bytesPerSample;
  final bytes = Uint8List(44 + dataSize);
  final header = ByteData.sublistView(bytes);
  bytes.setAll(0, 'RIFF'.codeUnits);
  header.setUint32(4, bytes.length - 8, Endian.little);
  bytes.setAll(8, 'WAVEfmt '.codeUnits);
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, sampleRate * bytesPerSample, Endian.little);
  header.setUint16(32, bytesPerSample, Endian.little);
  header.setUint16(34, bytesPerSample * 8, Endian.little);
  bytes.setAll(36, 'data'.codeUnits);
  header.setUint32(40, dataSize, Endian.little);
  return bytes;
}
