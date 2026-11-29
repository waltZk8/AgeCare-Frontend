import 'package:flutter_secure_storage/flutter_secure_storage.dart';

// The previous photo recovery selected this file first on Android. The
// plugin kept that name for subsequent operations, including session writes.
// Keep it explicit so existing encrypted and pre-migration entries remain
// accessible regardless of which feature reads first. iOS keeps its defaults.
const deviceStorage = FlutterSecureStorage(
  aOptions: AndroidOptions(
    encryptedSharedPreferences: true,
    sharedPreferencesName: 'agecare_photo_picker',
  ),
);
