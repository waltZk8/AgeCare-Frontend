import 'dart:typed_data';

String detectPhotoMime(Uint8List bytes) {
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
  throw const FormatException(
      'Selecciona una foto JPEG, PNG o WebP. Si está en HEIC, expórtala como JPEG.');
}
