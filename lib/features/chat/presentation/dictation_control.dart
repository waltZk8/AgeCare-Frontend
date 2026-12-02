import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speech_to_text/speech_to_text.dart';
import '../../../core/utils/request_id.dart';

abstract interface class DictationPort {
  Future<void> start(
      void Function(String) text, VoidCallback done, VoidCallback error);
  Future<void> cancel();
}

final dictationFactoryProvider =
    Provider<DictationPort Function()>((_) => DeviceDictation.new);

class DeviceDictation implements DictationPort {
  final _speech = SpeechToText();
  static const _channel = MethodChannel('cl.agecare.app/local_speech');
  int _generation = 0;
  String? _id;
  @override
  Future<void> start(
      void Function(String) text, VoidCallback done, VoidCallback error) async {
    final generation = ++_generation;
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        await _channel.invokeMethod<bool>('available') != true) {
      throw StateError('Local recognizer unavailable');
    }
    if (generation != _generation) return;
    final ready = await _speech.initialize(
      options: [SpeechToText.androidNoBluetooth],
    );
    if (!ready) throw StateError('Permission or recognizer unavailable');
    final locales = await _speech.locales();
    final spanish = locales
        .where((l) => l.localeId.toLowerCase().startsWith('es'))
        .toList();
    if (spanish.isEmpty) throw StateError('Spanish model unavailable');
    if (generation != _generation) return;
    final locale = spanish
            .where(
                (l) => l.localeId.replaceAll('-', '_').toLowerCase() == 'es_cl')
            .firstOrNull ??
        spanish.first;
    final id = newRequestId();
    _id = id;
    _channel.setMethodCallHandler((call) async {
      final data = call.arguments;
      if (call.method != 'event' ||
          data is! Map ||
          data['id'] != id ||
          generation != _generation) {
        return;
      }
      if (data['text'] is String) {
        text(data['text'] as String);
      }
      if (data['error'] == true) {
        error();
      }
      if (data['done'] == true) {
        done();
      }
    });
    await _channel
        .invokeMethod<void>('start', {'id': id, 'locale': locale.localeId});
  }

  @override
  Future<void> cancel() async {
    ++_generation;
    final id = _id;
    _id = null;
    if (id != null) {
      await _channel.invokeMethod<void>('cancel', {'id': id});
    }
  }
}

class DictationControl extends ConsumerStatefulWidget {
  const DictationControl(
      {super.key,
      required this.draft,
      required this.enabled,
      required this.onActive,
      this.onPending,
      this.limit = 2000});
  final TextEditingController draft;
  final bool enabled;
  final int limit;
  final ValueChanged<bool> onActive;
  final ValueChanged<bool>? onPending;
  @override
  ConsumerState<DictationControl> createState() => _DictationState();
}

class _DictationState extends ConsumerState<DictationControl>
    with WidgetsBindingObserver {
  late final _port = ref.read(dictationFactoryProvider)();
  int _epoch = 0;
  bool _active = false, _starting = false, _used = false;
  String _text = '';
  String? _error;
  bool _live(int e) => mounted && e == _epoch && widget.enabled;
  void _pending() => widget.onPending?.call(_active || _text.isNotEmpty);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  Future<void> _start() async {
    if (!widget.enabled || _active) return;
    final e = ++_epoch;
    _used = true;
    setState(() {
      _active = true;
      _starting = true;
      _text = '';
      _error = null;
    });
    widget.onActive(true);
    _pending();
    try {
      await _port.start((s) {
        if (_live(e)) {
          setState(() => _text = s);
          _pending();
        }
      }, () {
        if (_live(e)) {
          setState(() {
            _active = false;
            _starting = false;
          });
          widget.onActive(false);
          _pending();
        }
      }, () {
        if (_live(e)) {
          _error =
              'El dictado local no pudo continuar. Conservamos el texto reconocido; puedes escribir o reintentar.';
          unawaited(_stop());
        }
      }).timeout(const Duration(seconds: 8));
      if (_live(e)) {
        setState(() => _starting = false);
      }
    } catch (_) {
      if (_live(e)) {
        _error =
            'Dictado local no disponible. Revisa el permiso de micrófono y el modelo español sin conexión. Puedes seguir escribiendo.';
        await _stop();
      }
    }
  }

  Future<void> _stop() async {
    ++_epoch;
    if (mounted) {
      setState(() {
        _active = false;
        _starting = false;
      });
      widget.onActive(false);
      _pending();
    }
    if (!_used) return;
    try {
      await _port.cancel().timeout(const Duration(seconds: 2));
    } catch (_) {/* Navigation remains available. */}
  }

  void _append() {
    final current = widget.draft.text;
    final combined = current.isEmpty ? _text : '$current ${_text.trim()}';
    if (combined.characters.length > widget.limit) {
      setState(() => _error =
          'El dictado supera el límite del mensaje. Conservamos el texto para que lo revises.');
      return;
    }
    widget.draft.value = TextEditingValue(
        text: combined,
        selection: TextSelection.collapsed(offset: combined.length));
    ++_epoch;
    if (_used) {
      unawaited(_port
          .cancel()
          .timeout(const Duration(seconds: 2))
          .catchError((Object _) {}));
    }
    setState(() => _text = '');
    _pending();
  }

  @override
  void didUpdateWidget(covariant DictationControl old) {
    super.didUpdateWidget(old);
    if (old.enabled && !widget.enabled && _active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_stop());
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _active) {
      unawaited(_stop());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ++_epoch;
    if (_used) {
      unawaited(_port
          .cancel()
          .timeout(const Duration(seconds: 2))
          .catchError((Object _) {}));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FilledButton.tonalIcon(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
            onPressed: _active
                ? () => _stop()
                : widget.enabled
                    ? _start
                    : null,
            icon: Icon(_active ? Icons.stop : Icons.mic),
            label: Text(_active
                ? (_starting
                    ? 'Cancelar preparación del dictado'
                    : 'Detener dictado')
                : 'Dictar mensaje')),
        if (_text.isNotEmpty) ...[
          const Text(
              'Texto reconocido: revísalo antes de agregarlo al mensaje.'),
          SelectableText(_text),
          TextButton(
              onPressed: widget.enabled && !_active ? _append : null,
              child: const Text('Agregar dictado al mensaje')),
          TextButton(
              onPressed: _active
                  ? null
                  : () {
                      ++_epoch;
                      setState(() => _text = '');
                      _pending();
                    },
              child: const Text('Descartar dictado')),
        ],
        if (_error != null) Text(_error!),
      ]);
}
