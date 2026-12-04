import 'dart:io';
import 'dart:math' show sqrt;
import 'dart:typed_data';

Future<List<double>> extractPeaks(String wavPath, {int buckets = 64}) async {
  try {
    final bytes = await File(wavPath).readAsBytes();
    if (bytes.length <= 44) return const [];
    if (bytes[0] != 'R'.codeUnitAt(0) || bytes[1] != 'I'.codeUnitAt(0)) {
      return const [];
    }
    final samples = _pcm16ToFloat32(bytes.sublist(44));
    if (samples.isEmpty) return const [];

    final blockSize = (samples.length / buckets).ceil();
    final peaks = List<double>.filled(buckets, 0.0);
    double globalMax = 1e-9;
    for (int b = 0; b < buckets; b++) {
      final start = b * blockSize;
      final end = (start + blockSize).clamp(0, samples.length);
      double sumSq = 0.0;
      for (int i = start; i < end; i++) {
        sumSq += samples[i] * samples[i];
      }
      final rms = end > start ? sqrt(sumSq / (end - start)) : 0.0;
      peaks[b] = rms;
      if (rms > globalMax) globalMax = rms;
    }
    const floor = 0.08;
    for (int i = 0; i < peaks.length; i++) {
      final normalized = peaks[i] / globalMax;
      peaks[i] = (normalized < floor ? floor : normalized).clamp(0.0, 1.0);
    }
    return peaks;
  } catch (_) {
    return const [];
  }
}

Float32List _pcm16ToFloat32(Uint8List bytes) {
  final out = Float32List(bytes.lengthInBytes ~/ 2);
  final bd = ByteData.sublistView(bytes);
  for (int i = 0; i < out.length; i++) {
    out[i] = bd.getInt16(i * 2, Endian.little) / 32768.0;
  }
  return out;
}
