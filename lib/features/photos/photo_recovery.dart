import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/storage/device_storage.dart';
import '../../core/utils/photo_mime.dart';
import '../auth/presentation/providers/session_provider.dart';

typedef PhotoDestination = ({String user, String patient, String panel});

const _store = deviceStorage;
const _key = 'circle_photo_picker_v1';
const _lifetime = Duration(minutes: 30);
bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

Future<Uint8List> readPickedPhoto(XFile image) async {
  if (await image.length() > 2 * 1024 * 1024) {
    throw const FormatException('Selecciona una foto de hasta 2 MB.');
  }
  final bytes = await image.readAsBytes();
  detectPhotoMime(bytes);
  return bytes;
}

class RecoveredPhoto {
  final PhotoDestination destination;
  final DateTime expires;
  final XFile file;
  const RecoveredPhoto(this.destination, this.expires, this.file);
}

final recoveredPhotoProvider = StateProvider<RecoveredPhoto?>((_) => null);

typedef PhotoRecoveryResult = ({RecoveredPhoto? photo, bool interrupted});
Future<PhotoRecoveryResult>? _startupRecovery;

/// Starts once without delaying the first frame. Photo actions wait for it
/// before creating a new picker destination.
Future<PhotoRecoveryResult> initializePhotoRecovery() =>
    _startupRecovery ??= recoverAndroidPhoto().whenComplete(() {
      _startupRecovery = null;
    });

/// Android returns the file separately from the originating Flutter route.
Future<PhotoRecoveryResult> recoverAndroidPhoto({ImagePicker? picker}) async {
  if (!_android) return (photo: null, interrupted: false);
  var interrupted = false;
  try {
    const wait = Duration(seconds: 8);
    final result =
        await (picker ?? ImagePicker()).retrieveLostData().timeout(wait);
    interrupted = !result.isEmpty;
    final marker = await _store.read(key: _key).timeout(wait);
    await _store.delete(key: _key).timeout(wait);
    final file = result.files?.firstOrNull ?? result.file;
    if (file != null && marker != null) {
      final data = jsonDecode(marker);
      final expires = DateTime.parse(data['expires']);
      if (DateTime.now().isBefore(expires)) {
        final PhotoDestination destination = (
          user: data['user'],
          patient: data['patient'],
          panel: data['panel']
        );
        return (
          photo: RecoveredPhoto(destination, expires, file),
          interrupted: true
        );
      }
    }
  } catch (_) {
    // Storage or picker failure must not prevent sign-in.
  }
  return (photo: null, interrupted: interrupted);
}

PhotoDestination? photoDestination(
    WidgetRef ref, String patient, String panel) {
  if (!ref.exists(sessionProvider)) return null;
  final user = ref.read(sessionProvider).valueOrNull?.id;
  return user == null ? null : (user: user, patient: patient, panel: panel);
}

bool canRestorePhoto(RecoveredPhoto? photo, PhotoDestination? destination) =>
    photo != null &&
    photo.destination == destination &&
    DateTime.now().isBefore(photo.expires);

typedef PhotoPickerAction = Future<Uint8List?> Function(
    {PhotoDestination? destination});

bool _pickerActive = false;

/// An OCR capture must never inherit a chat/gallery recovery destination.
/// Only transient routing metadata is removed; no image or user record is deleted.
Future<T> privatePhotoCapture<T>(Future<T> Function() capture) async {
  if (_startupRecovery case final pending?) await pending;
  if (_pickerActive) {
    throw const FormatException('Ya hay una selección de foto en curso.');
  }
  _pickerActive = true;
  try {
    if (_android) {
      await _store.delete(key: _key).timeout(const Duration(seconds: 2));
    }
    return await capture();
  } finally {
    if (_android) {
      try {
        await _store.delete(key: _key).timeout(const Duration(seconds: 2));
      } catch (_) {
        /* No recoverable circle destination for a private capture. */
      }
    }
    _pickerActive = false;
  }
}

Future<Uint8List?> pickNativePhoto({PhotoDestination? destination}) async {
  if (_startupRecovery case final pending?) await pending;
  if (_pickerActive) {
    throw const FormatException('Ya hay una selección de foto en curso.');
  }
  _pickerActive = true;
  try {
    if (_android) {
      if (destination == null) {
        // A profile avatar also uses the system picker. Never associate it with a circle.
        await _store.delete(key: _key);
      } else {
        await _store.write(
            key: _key,
            value: jsonEncode({
              'user': destination.user,
              'patient': destination.patient,
              'panel': destination.panel,
              'expires':
                  DateTime.now().toUtc().add(_lifetime).toIso8601String(),
            }));
      }
    }
    final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 78,
        requestFullMetadata: false);
    return file == null ? null : await readPickedPhoto(file);
  } finally {
    if (_android) {
      try {
        await _store.delete(key: _key);
      } catch (_) {
        // Every launch consumes or replaces the previous marker before opening the picker.
      }
    }
    _pickerActive = false;
  }
}

bool hasCircleRecovery(WidgetRef ref, String patient, String panel) {
  final photo = ref.watch(recoveredPhotoProvider);
  return photo != null &&
      canRestorePhoto(photo, photoDestination(ref, patient, panel));
}

Future<Uint8List?> chooseCirclePhoto(
    WidgetRef ref, String patient, String panel, PhotoPickerAction pick) async {
  final original = photoDestination(ref, patient, panel);
  if (_startupRecovery case final pending?) await pending;
  if (!ref.context.mounted ||
      photoDestination(ref, patient, panel) != original) {
    return null;
  }
  final destination = photoDestination(ref, patient, panel);
  final recovered = ref.read(recoveredPhotoProvider);
  if (canRestorePhoto(recovered, destination)) {
    ref.read(recoveredPhotoProvider.notifier).state = null;
    return readPickedPhoto(recovered!.file);
  }
  return pick(destination: destination);
}
