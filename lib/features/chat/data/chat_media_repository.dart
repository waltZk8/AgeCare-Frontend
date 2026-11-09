import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/providers/core_providers.dart';

final chatMediaRepositoryProvider = Provider<ChatMediaRepository>(
  (ref) => ChatMediaRepository(ref.watch(apiClientProvider)),
);

class ChatMediaRepository {
  final ApiClient api;
  const ChatMediaRepository(this.api);

  Future<void> sendVoice(
    String patientId,
    String clientId,
    Uint8List wav,
    CancelToken cancel,
  ) =>
      guardApiCall(() async {
        await api.dio.post(
          '/patients/$patientId/messages/attachments',
          data: {
            'client_id': clientId,
            'kind': 'audio',
            'media_type': 'audio/wav',
            'content_base64': base64Encode(wav),
          },
          cancelToken: cancel,
        );
      });

  Future<void> sendPhoto(
    String patientId,
    String clientId,
    Uint8List bytes,
    CancelToken cancel,
  ) =>
      guardApiCall(() async {
        await api.dio.post(
          '/patients/$patientId/messages/attachments',
          data: {
            'client_id': clientId,
            'kind': 'image',
            'media_type': _photoMime(bytes),
            'content_base64': base64Encode(bytes),
          },
          cancelToken: cancel,
        );
      });

  String _photoMime(Uint8List bytes) {
    if (bytes.length >= 12) {
      if (bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff) {
        return 'image/jpeg';
      }
      if (bytes[0] == 0x89 && String.fromCharCodes(bytes, 1, 4) == 'PNG') {
        return 'image/png';
      }
      if (String.fromCharCodes(bytes, 0, 4) == 'RIFF' &&
          String.fromCharCodes(bytes, 8, 12) == 'WEBP') {
        return 'image/webp';
      }
    }
    throw const FormatException('Usa una imagen JPEG, PNG o WebP.');
  }

  Future<Uint8List> load(
    String patientId,
    String messageId,
    String mime,
    CancelToken cancel,
  ) =>
      guardApiCall(() async {
        final response = await api.dio.get<Map<String, dynamic>>(
          '/patients/$patientId/messages/attachments/$messageId',
          cancelToken: cancel,
        );
        final data = response.data;
        final content = data?['content_base64'];
        if (data?['media_type'] != mime ||
            content is! String ||
            content.isEmpty ||
            content.length > 2800000) {
          throw const FormatException('Adjunto inválido');
        }
        return base64Decode(content);
      });
}

const voiceSampleRate = 16000;
const voiceBytesPerSecond = voiceSampleRate * 2;
const maxVoiceBytes = voiceBytesPerSecond * 58;

Uint8List encodeVoiceWav(Uint8List pcm) {
  if (pcm.length < 3200 || pcm.length > maxVoiceBytes || pcm.length.isOdd) {
    throw const FormatException('Graba entre 0,1 y 58 segundos de audio.');
  }
  final buffer = Uint8List(44 + pcm.length);
  final header = ByteData.sublistView(buffer);
  void tag(int start, String value) =>
      buffer.setRange(start, start + value.length, value.codeUnits);
  tag(0, 'RIFF');
  header.setUint32(4, buffer.length - 8, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, voiceSampleRate, Endian.little);
  header.setUint32(28, voiceBytesPerSecond, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  header.setUint32(40, pcm.length, Endian.little);
  buffer.setRange(44, buffer.length, pcm);
  return buffer;
}
