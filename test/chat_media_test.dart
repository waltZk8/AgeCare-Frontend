import 'dart:typed_data';

import 'package:agecare_app/features/chat/data/chat_media_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('nota de voz WAV mono conserva PCM y límites de la API', () {
    final raw = Uint8List(voiceBytesPerSecond);
    raw[0] = 13;
    raw[raw.length - 1] = 37;
    final wav = encodeVoiceWav(raw);
    final header = ByteData.sublistView(wav);
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
    expect(header.getUint16(22, Endian.little), 1);
    expect(header.getUint32(24, Endian.little), voiceSampleRate);
    expect(header.getUint32(40, Endian.little), raw.length);
    expect(wav[44], 13);
    expect(wav.last, 37);
    expect(() => encodeVoiceWav(Uint8List(1)), throwsFormatException);
    expect(() => encodeVoiceWav(Uint8List(maxVoiceBytes + 2)),
        throwsFormatException);
  });
}
