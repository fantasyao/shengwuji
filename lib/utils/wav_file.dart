import 'dart:io';
import 'dart:typed_data';

Future<String> writeWavFile(
  Uint8List pcmBytes,
  String filePath, {
  int sampleRate = 16000,
}) async {
  final header = _wavHeader(pcmBytes.length, sampleRate, 1, 16);
  final out = BytesBuilder();
  out.add(header);
  out.add(pcmBytes);

  final file = File(filePath);
  await file.writeAsBytes(out.toBytes(), flush: true);
  return filePath;
}

Uint8List _wavHeader(
  int pcmDataLength,
  int sampleRate,
  int channels,
  int bitsPerSample,
) {
  final bytesPerSample = (bitsPerSample / 8).round();
  final byteRate = sampleRate * channels * bytesPerSample;
  final blockAlign = channels * bytesPerSample;
  final subchunk2Size = pcmDataLength;
  final chunkSize = 36 + subchunk2Size;

  final header = ByteData(44);
  header.setUint8(0, 'R'.codeUnitAt(0));
  header.setUint8(1, 'I'.codeUnitAt(0));
  header.setUint8(2, 'F'.codeUnitAt(0));
  header.setUint8(3, 'F'.codeUnitAt(0));
  header.setUint32(4, chunkSize, Endian.little);
  header.setUint8(8, 'W'.codeUnitAt(0));
  header.setUint8(9, 'A'.codeUnitAt(0));
  header.setUint8(10, 'V'.codeUnitAt(0));
  header.setUint8(11, 'E'.codeUnitAt(0));
  header.setUint8(12, 'f'.codeUnitAt(0));
  header.setUint8(13, 'm'.codeUnitAt(0));
  header.setUint8(14, 't'.codeUnitAt(0));
  header.setUint8(15, ' '.codeUnitAt(0));
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, channels, Endian.little);
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, byteRate, Endian.little);
  header.setUint16(32, blockAlign, Endian.little);
  header.setUint16(34, bitsPerSample, Endian.little);
  header.setUint8(36, 'd'.codeUnitAt(0));
  header.setUint8(37, 'a'.codeUnitAt(0));
  header.setUint8(38, 't'.codeUnitAt(0));
  header.setUint8(39, 'a'.codeUnitAt(0));
  header.setUint32(40, subchunk2Size, Endian.little);
  return header.buffer.asUint8List();
}
