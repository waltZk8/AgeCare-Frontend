import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> showInstallVoice(BuildContext context) => showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Falta una voz en español'),
        content: const Text(
            'Este dispositivo no puede leer en voz alta por ahora. Puedes seguir leyendo en pantalla o configurar una voz en español en los ajustes.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Entendido')),
          if (!kIsWeb && Theme.of(dialog).platform == TargetPlatform.android)
            FilledButton(
              onPressed: () async {
                if (await _openVoiceStore() && dialog.mounted) {
                  Navigator.pop(dialog);
                } else if (dialog.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text(
                          'No pudimos abrir la tienda. Busca «Servicios de voz de Google» en los ajustes o en Play Store.')));
                  Navigator.pop(dialog);
                }
              },
              child: const Text('Instalar voz'),
            ),
        ],
      ),
    );

Future<bool> _openVoiceStore() async {
  for (final address in [
    'market://details?id=com.google.android.tts',
    'https://play.google.com/store/apps/details?id=com.google.android.tts',
  ]) {
    try {
      if (await launchUrl(Uri.parse(address),
          mode: LaunchMode.externalApplication)) {
        return true;
      }
    } catch (_) {
      // Some devices have no handler for market://.
    }
  }
  return false;
}
