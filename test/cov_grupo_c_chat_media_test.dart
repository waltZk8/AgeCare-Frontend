import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/chat/data/chat_media_repository.dart';
import 'package:agecare_app/features/chat/data/chat_repository.dart';
import 'package:agecare_app/features/chat/presentation/chat_media_dialogs.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record/record.dart';

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFElEQVR4nGNUrG1nwAaYsIoOWgkA6UABNdrOqTwAAAAASUVORK5CYII=';

/// Plataforma de grabación falsa: entrega los trozos de PCM que la prueba emite.
class _FakeRecord extends RecordPlatform {
  bool permission = true;
  Object? startError;
  bool stopFails = false;
  int starts = 0, stops = 0, disposals = 0;
  RecordConfig? config;
  StreamController<Uint8List>? _chunks;

  void emit(int bytes) => _chunks!.add(Uint8List(bytes));
  void emitError() => _chunks!.addError(StateError('micrófono caído'));

  @override
  Future<void> create(String recorderId) async {}
  @override
  Future<bool> hasPermission(String recorderId, {bool request = true}) async =>
      permission;
  @override
  Future<Stream<Uint8List>> startStream(
      String recorderId, RecordConfig config) async {
    starts++;
    if (startError != null) throw startError!;
    this.config = config;
    _chunks = StreamController<Uint8List>();
    return _chunks!.stream;
  }

  @override
  Future<String?> stop(String recorderId) async {
    stops++;
    if (stopFails) throw StateError('no se pudo detener');
    return null;
  }

  @override
  Future<void> dispose(String recorderId) async => disposals++;
  @override
  Stream<RecordState> onStateChanged(String recorderId) => const Stream.empty();
  @override
  void setOnConfigChanged(
      String recorderId, void Function(RecordConfig config)? handler) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Media implements ChatMediaRepository {
  Completer<Uint8List>? content;
  Object? loadError;
  Completer<void>? sendGate;
  final sendErrors = <Object>[];
  final loads = <List<String>>[];
  final clientIds = <String>[];
  final wavs = <Uint8List>[];
  final tokens = <CancelToken>[];
  CancelToken? loadToken;

  @override
  Future<Uint8List> load(
      String patientId, String messageId, String mime, CancelToken cancel) {
    loads.add([patientId, messageId, mime]);
    loadToken = cancel;
    if (loadError != null) return Future.error(loadError!);
    return (content ??= Completer<Uint8List>()).future;
  }

  @override
  Future<void> sendVoice(String patientId, String clientId, Uint8List wav,
      CancelToken cancel) async {
    clientIds.add(clientId);
    wavs.add(wav);
    tokens.add(cancel);
    if (sendGate != null) await sendGate!.future;
    if (sendErrors.isNotEmpty) throw sendErrors.removeAt(0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Session extends SessionController {
  @override
  Future<SessionUser?> build() async => const SessionUser(
      id: 'qa-1',
      fullName: 'Persona ficticia',
      email: 'qa@example.com',
      profile: RoleType.family,
      emailVerified: true);

  @override
  Future<void> logout() async => state = const AsyncData(null);
}

late Directory _cache;
late _FakeRecord _record;
final _audioCalls = <MethodCall>[];
final _sinks = <String, MockStreamHandlerEventSink>{};
bool _cacheAvailable = true;

void _mockAudioAndFiles() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers.global'), (_) async => null);
  messenger.setMockStreamHandler(
      const EventChannel('xyz.luan/audioplayers.global/events'),
      MockStreamHandler.inline(onListen: (_, __) {}));
  messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers'), (call) async {
    _audioCalls.add(call);
    final id = (call.arguments as Map)['playerId'] as String;
    if (call.method == 'create') {
      messenger.setMockStreamHandler(
          EventChannel('xyz.luan/audioplayers/events/$id'),
          MockStreamHandler.inline(onListen: (_, sink) {
        _sinks[id] = sink;
      }));
    }
    if (call.method == 'setSourceUrl') {
      _sinks[id]?.success({'event': 'audio.onPrepared', 'value': true});
    }
    return null;
  });
  messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => call.method == 'getTemporaryDirectory' && _cacheAvailable
          ? _cache.path
          : null);
}

/// Deja avanzar la entrada/salida real (archivos) y los microtareas simulados.
Future<void> _settleIo(WidgetTester t, {int rounds = 6}) async {
  for (var i = 0; i < rounds; i++) {
    await t
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await t.pump();
  }
}

/// Las cancelaciones de flujos terminan en la cola real de microtareas, por eso
/// se alterna un respiro real con los fotogramas simulados.
Future<void> _spin(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.pump();
    await t
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
  }
  await t.pump();
}

Future<ProviderContainer> _boot(WidgetTester t, _Media media,
    {_Session? session}) async {
  final container = ProviderContainer(overrides: [
    sessionProvider.overrideWith(() => session ?? _Session()),
    chatMediaRepositoryProvider.overrideWithValue(media),
  ]);
  addTearDown(container.dispose);
  await t.runAsync(() => container.read(sessionProvider.future));
  return container;
}

Widget _app(
        ProviderContainer container, Widget child) =>
    UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: child))));

ChatMessage _message(String kind) => ChatMessage(
    id: 'msg-$kind',
    author: 'Familia QA',
    text: '',
    role: RoleType.family,
    createdAt: DateTime(2026, 12, 2),
    isMine: false,
    attachmentKind: kind,
    canViewAttachment: true);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    _cache = Directory.systemTemp.createTempSync('cov_grupoC_');
    // El alcance global del reproductor guarda un Completer: se inicializa en
    // la zona real para que todas las pruebas puedan esperarlo.
    _mockAudioAndFiles();
    await AudioPlayer.global.ensureInitialized();
  });
  tearDownAll(() {
    if (_cache.existsSync()) _cache.deleteSync(recursive: true);
  });
  setUp(() {
    _record = _FakeRecord();
    RecordPlatform.instance = _record;
    _audioCalls.clear();
    _sinks.clear();
    _cacheAvailable = true;
    _mockAudioAndFiles();
  });

  group('InlineVoiceComposer', () {
    late _Media media;
    late int closed, sent;

    Future<ProviderContainer> mount(WidgetTester t,
        {_Session? session, String patient = 'paciente-1'}) async {
      media = _Media();
      closed = 0;
      sent = 0;
      final container = await _boot(t, media, session: session);
      await t.pumpWidget(_app(
          container,
          InlineVoiceComposer(
              patientId: patient,
              onClose: () => closed++,
              onSent: () => sent++)));
      await _spin(t);
      return container;
    }

    Future<void> record(WidgetTester t, {int bytes = 16000}) async {
      _record.emit(bytes);
      await _spin(t);
    }

    Future<void> unmount(WidgetTester t) async {
      await t.pumpWidget(const SizedBox.shrink());
      await _settleIo(t, rounds: 3);
    }

    testWidgets('al abrir pide el micrófono y graba en PCM 16 kHz mono',
        (t) async {
      await mount(t);
      expect(_record.starts, 1);
      expect(_record.config!.encoder, AudioEncoder.pcm16bits);
      expect(_record.config!.sampleRate, voiceSampleRate);
      expect(_record.config!.numChannels, 1);
      expect(find.text('Nota de voz'), findsOneWidget);
      expect(find.text('Grabando. Pulsa Detener al terminar.'), findsOneWidget);
      expect(find.text('Detener'), findsOneWidget);
      expect(find.byIcon(Icons.stop), findsOneWidget);
      expect(find.text('Enviar nota'), findsNothing);
      await unmount(t);
      expect(_record.disposals, 1);
    });

    testWidgets('sin permiso avisa y permite reintentar cuando se concede',
        (t) async {
      _record.permission = false;
      await mount(t);
      expect(_record.starts, 0);
      expect(find.text('Permite el micrófono en los ajustes para grabar.'),
          findsOneWidget);
      expect(find.text('Grabar'), findsOneWidget);
      _record.permission = true;
      await t.tap(find.text('Grabar'));
      await _spin(t);
      expect(_record.starts, 1);
      expect(find.text('Permite el micrófono en los ajustes para grabar.'),
          findsNothing);
      expect(find.text('Detener'), findsOneWidget);
      await unmount(t);
    });

    testWidgets('si el micrófono no arranca informa y vuelve a ofrecer grabar',
        (t) async {
      _record.startError = StateError('ocupado');
      await mount(t);
      expect(find.text('No pudimos iniciar la grabación.'), findsOneWidget);
      expect(find.text('Grabar'), findsOneWidget);
      expect(find.text('Detener'), findsNothing);
      await unmount(t);
    });

    testWidgets('detener convierte lo grabado en WAV y lo envía con UUID',
        (t) async {
      await mount(t);
      await record(t);
      await record(t);
      await t.tap(find.text('Detener'));
      await _spin(t);
      expect(_record.stops, 1);
      expect(find.text('La nota se compartirá cuando pulses Enviar.'),
          findsOneWidget);
      expect(find.text('Escuchar'), findsOneWidget);
      expect(find.text('Detener audio'), findsOneWidget);
      expect(find.text('Grabar'), findsNothing);
      await t.tap(find.text('Enviar nota'));
      await _spin(t);
      expect(sent, 1);
      expect(closed, 0);
      final wav = media.wavs.single;
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(wav.length, 44 + 32000);
      expect(
          media.clientIds.single,
          matches(RegExp(
              r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
      await unmount(t);
    });

    testWidgets('una grabación demasiado corta se descarta con mensaje',
        (t) async {
      await mount(t);
      await record(t, bytes: 100);
      await t.tap(find.text('Detener'));
      await _spin(t);
      expect(find.text('La grabación quedó incompleta. Intenta de nuevo.'),
          findsOneWidget);
      expect(find.text('Grabar'), findsOneWidget);
      expect(find.text('Enviar nota'), findsNothing);
      await unmount(t);
    });

    testWidgets('si el micrófono falla al detener conserva el mensaje de error',
        (t) async {
      await mount(t);
      await record(t);
      _record.stopFails = true;
      await t.tap(find.text('Detener'));
      await _spin(t);
      expect(find.text('La grabación quedó incompleta. Intenta de nuevo.'),
          findsOneWidget);
      expect(find.text('Enviar nota'), findsNothing);
      await unmount(t);
    });

    testWidgets('sin red el envío conserva la nota y reintenta el mismo UUID',
        (t) async {
      await mount(t);
      await record(t);
      await t.tap(find.text('Detener'));
      await _spin(t);
      media.sendErrors.add(ApiException.network());
      await t.tap(find.text('Enviar nota'));
      await _spin(t);
      expect(find.text(ApiException.network().message), findsOneWidget);
      expect(sent, 0);
      expect(find.text('Enviar nota'), findsOneWidget);
      await t.tap(find.text('Enviar nota'));
      await _spin(t);
      expect(sent, 1);
      expect(media.clientIds, hasLength(2));
      expect(media.clientIds.first, media.clientIds.last);
      expect(media.wavs.first, media.wavs.last);
      await unmount(t);
    });

    testWidgets('un error desconocido pide reintentar la misma grabación',
        (t) async {
      await mount(t);
      await record(t);
      await t.tap(find.text('Detener'));
      await _spin(t);
      media.sendErrors.add(StateError('respuesta perdida'));
      await t.tap(find.text('Enviar nota'));
      await _spin(t);
      expect(
          find.text(
              'No pudimos confirmar el envío. Reintenta la misma grabación.'),
          findsOneWidget);
      expect(find.text('Enviar nota'), findsOneWidget);
      await unmount(t);
    });

    testWidgets(
        'si el círculo retira el acceso la nota se borra y no se reenvía',
        (t) async {
      await mount(t);
      await record(t);
      await t.tap(find.text('Detener'));
      await _spin(t);
      media.sendErrors.add(const ApiException(
          statusCode: 403, code: 'FORBIDDEN', message: 'Ya no tienes acceso'));
      await t.tap(find.text('Enviar nota'));
      await _spin(t);
      expect(find.text('Ya no tienes acceso'), findsOneWidget);
      expect(find.text('Enviar nota'), findsNothing);
      expect(find.text('Grabar'), findsNothing);
      expect(find.text('Escuchar'), findsNothing);
      expect(find.text('Descartar'), findsOneWidget);
      expect(sent, 0);
      await unmount(t);
    });

    testWidgets('Descartar cierra el compositor sin enviar', (t) async {
      await mount(t);
      await t.tap(find.text('Descartar'));
      await _spin(t);
      expect(closed, 1);
      expect(media.wavs, isEmpty);
      await unmount(t);
    });

    testWidgets('al llegar al límite de 58 s corta el audio y lo recorta',
        (t) async {
      await mount(t);
      await record(t, bytes: maxVoiceBytes - 100);
      expect(find.text('Grabando. Pulsa Detener al terminar.'), findsOneWidget);
      await record(t, bytes: 500);
      expect(_record.stops, 1);
      expect(find.text('La nota se compartirá cuando pulses Enviar.'),
          findsOneWidget);
      await t.tap(find.text('Enviar nota'));
      await _spin(t);
      expect(media.wavs.single.length, 44 + maxVoiceBytes);
      await unmount(t);
    });

    testWidgets('el temporizador de 58 segundos detiene la grabación',
        (t) async {
      await mount(t);
      await record(t);
      await t.pump(const Duration(seconds: 57));
      expect(find.text('Detener'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      await _spin(t);
      expect(_record.stops, 1);
      expect(find.text('Enviar nota'), findsOneWidget);
      await unmount(t);
    });

    testWidgets('un error del flujo de audio detiene y conserva lo grabado',
        (t) async {
      await mount(t);
      await record(t);
      _record.emitError();
      await _spin(t);
      expect(_record.stops, 1);
      expect(find.text('Enviar nota'), findsOneWidget);
      await unmount(t);
    });

    testWidgets('al pasar a segundo plano la app deja de grabar', (t) async {
      await mount(t);
      await record(t);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await _spin(t);
      expect(_record.stops, 1);
      // En segundo plano no se dibujan fotogramas: se comprueba al volver.
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _spin(t);
      expect(find.text('Enviar nota'), findsOneWidget);
      expect(find.text('Detener'), findsNothing);
      await unmount(t);
    });

    testWidgets(
        'cerrar sesión cancela el envío en curso y cierra el compositor',
        (t) async {
      final session = _Session();
      await mount(t, session: session);
      await record(t);
      await t.tap(find.text('Detener'));
      await _spin(t);
      media.sendGate = Completer<void>();
      await t.tap(find.text('Enviar nota'));
      await _spin(t);
      expect(media.tokens.single.isCancelled, isFalse);
      await session.logout();
      await _spin(t);
      expect(media.tokens.single.isCancelled, isTrue);
      expect(closed, 1);
      media.sendGate!.complete();
      await _spin(t);
      expect(sent, 0);
      await unmount(t);
    });

    testWidgets('escuchar reproduce un WAV privado y detener audio lo para',
        (t) async {
      await mount(t);
      await record(t);
      await t.tap(find.text('Detener'));
      await _spin(t);
      await t.tap(find.text('Escuchar'));
      await _settleIo(t);
      final source = _audioCalls
          .lastWhere((c) => c.method == 'setSourceUrl')
          .arguments as Map;
      expect(source['url'], endsWith('voice.wav'));
      expect(source['url'], startsWith(_cache.path));
      expect(source['mimeType'], 'audio/wav');
      expect(source['isLocal'], true);
      expect(_audioCalls.map((c) => c.method), contains('resume'));
      final directories = _cache
          .listSync()
          .whereType<Directory>()
          .where((d) => d.path.contains('agecare-chat-'));
      expect(directories, hasLength(1));
      final stopsBefore = _audioCalls.where((c) => c.method == 'stop').length;
      await t.tap(find.text('Detener audio'));
      await _settleIo(t, rounds: 3);
      expect(_audioCalls.where((c) => c.method == 'stop').length,
          greaterThan(stopsBefore));
      await unmount(t);
      await _settleIo(t);
      expect(
          _cache
              .listSync()
              .whereType<Directory>()
              .where((d) => d.path.contains('agecare-chat-')),
          isEmpty);
    });

    testWidgets('si no se puede reproducir avisa sin perder la nota',
        (t) async {
      await mount(t);
      await record(t);
      await t.tap(find.text('Detener'));
      await _spin(t);
      _cacheAvailable = false;
      await t.tap(find.text('Escuchar'));
      await _settleIo(t, rounds: 3);
      expect(find.text('No pudimos reproducir la grabación.'), findsOneWidget);
      expect(find.text('Enviar nota'), findsOneWidget);
      await unmount(t);
    });
  });

  group('ChatAttachmentDialog', () {
    late _Media media;

    Future<ProviderContainer> open(WidgetTester t, ChatMessage message,
        {VoidCallback? onClose,
        bool preview = false,
        _Session? session,
        bool dialog = false,
        Object? loadError}) async {
      media = _Media()..loadError = loadError;
      final container = await _boot(t, media, session: session);
      final attachment = ChatAttachmentDialog(
          patientId: 'paciente-1',
          message: message,
          onClose: onClose,
          photoPreview: preview);
      await t.pumpWidget(UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
              home: Scaffold(
                  body: dialog
                      ? Builder(
                          builder: (context) => TextButton(
                              onPressed: () => showDialog<void>(
                                  context: context, builder: (_) => attachment),
                              child: const Text('abrir')))
                      : SingleChildScrollView(child: attachment)))));
      if (dialog) {
        await t.tap(find.text('abrir'));
      }
      await t.pump();
      return container;
    }

    Future<void> unmount(WidgetTester t) async {
      await t.pumpWidget(const SizedBox.shrink());
      await _settleIo(t, rounds: 3);
    }

    testWidgets('una foto pide image/jpeg, muestra carga y luego la imagen',
        (t) async {
      await open(t, _message('image'), dialog: true);
      expect(media.loads.single, ['paciente-1', 'msg-image', 'image/jpeg']);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Foto del círculo'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      media.content!.complete(base64Decode(_png));
      await t.pump();
      await t.pump();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(Image), findsOneWidget);
      await t.tap(find.text('Cerrar'));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      await unmount(t);
    });

    testWidgets('si la foto no carga explica cómo revisar acceso y conexión',
        (t) async {
      await open(t, _message('image'),
          dialog: true, loadError: ApiException.network());
      await t.pump();
      expect(
          find.text(
              'No se pudo abrir el adjunto. Revisa tu acceso y conexión.'),
          findsOneWidget);
      expect(find.byType(Image), findsNothing);
      await unmount(t);
    });

    testWidgets('bytes que no son imagen muestran un aviso en vez de la foto',
        (t) async {
      await open(t, _message('image'), dialog: true);
      media.content!.complete(Uint8List.fromList([1, 2, 3, 4]));
      await t.pump();
      await _settleIo(t);
      expect(find.text('No se pudo mostrar la foto.'), findsOneWidget);
      await unmount(t);
    });

    testWidgets('la miniatura en línea no abre diálogo y respeta su tamaño',
        (t) async {
      await open(t, _message('image'), preview: true);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(ClipRRect), findsWidgets);
      final progress = find.byType(LinearProgressIndicator);
      expect(progress, findsOneWidget);
      media.content!.complete(base64Decode(_png));
      await t.pump();
      await t.pump();
      final size = t.getSize(find.byType(Image));
      expect(size.width, inInclusiveRange(160, 280));
      expect(size.height, inInclusiveRange(120, 220));
      await unmount(t);
    });

    testWidgets('al cerrar sesión la miniatura se vacía y cancela la descarga',
        (t) async {
      final session = _Session();
      await open(t, _message('image'), preview: true, session: session);
      expect(media.loadToken!.isCancelled, isFalse);
      await session.logout();
      await t.pump();
      await t.pump();
      expect(media.loadToken!.isCancelled, isTrue);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(Image), findsNothing);
      await unmount(t);
    });

    testWidgets('al cerrar sesión el diálogo de foto se cierra solo',
        (t) async {
      final session = _Session();
      await open(t, _message('image'), dialog: true, session: session);
      expect(find.byType(AlertDialog), findsOneWidget);
      await session.logout();
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(media.loadToken!.isCancelled, isTrue);
      await unmount(t);
    });

    testWidgets('el audio pide audio/mpeg y ofrece escuchar, detener y cerrar',
        (t) async {
      var closed = 0;
      await open(t, _message('audio'), onClose: () => closed++);
      expect(media.loads.single, ['paciente-1', 'msg-audio', 'audio/mpeg']);
      expect(find.text('Escuchar'), findsNothing);
      media.content!.complete(Uint8List.fromList(List.filled(64, 1)));
      await t.pump();
      await t.pump();
      expect(find.text('Escuchar'), findsOneWidget);
      expect(find.text('Detener'), findsOneWidget);
      expect(find.text('Cerrar audio'), findsOneWidget);
      await t.tap(find.text('Cerrar audio'));
      expect(closed, 1);
      await unmount(t);
    });

    testWidgets('escuchar un audio recibido lo reproduce como MP3 privado',
        (t) async {
      await open(t, _message('audio'), onClose: () {});
      media.content!.complete(Uint8List.fromList(List.filled(64, 1)));
      await t.pump();
      await t.pump();
      await t.tap(find.text('Escuchar'));
      await _settleIo(t);
      final source = _audioCalls
          .lastWhere((c) => c.method == 'setSourceUrl')
          .arguments as Map;
      expect(source['url'], endsWith('voice.mp3'));
      expect(source['mimeType'], 'audio/mpeg');
      expect(find.text('No se pudo reproducir el audio.'), findsNothing);
      await t.tap(find.text('Detener'));
      await _settleIo(t, rounds: 2);
      expect(_audioCalls.map((c) => c.method), contains('stop'));
      await unmount(t);
    });

    testWidgets('si el audio no se puede reproducir lo dice y deja reintentar',
        (t) async {
      await open(t, _message('audio'), onClose: () {});
      media.content!.complete(Uint8List.fromList(List.filled(64, 1)));
      await t.pump();
      await t.pump();
      _cacheAvailable = false;
      await t.tap(find.text('Escuchar'));
      await _settleIo(t, rounds: 3);
      expect(find.text('No se pudo reproducir el audio.'), findsOneWidget);
      final button = t.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, 'Escuchar'));
      expect(button.onPressed, isNotNull);
      await unmount(t);
    });

    testWidgets('al cerrar sesión un audio abierto avisa con onClose',
        (t) async {
      final session = _Session();
      var closed = 0;
      await open(t, _message('audio'),
          onClose: () => closed++, session: session);
      media.content!.complete(Uint8List.fromList(List.filled(64, 1)));
      await t.pump();
      await t.pump();
      await session.logout();
      await t.pump();
      await t.pump();
      expect(closed, 1);
      expect(media.loadToken!.isCancelled, isTrue);
      await unmount(t);
    });

    testWidgets('pasar a segundo plano no rompe un adjunto abierto', (t) async {
      await open(t, _message('audio'), onClose: () {});
      media.content!.complete(Uint8List.fromList(List.filled(64, 1)));
      await t.pump();
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await t.pump();
      expect(find.text('Escuchar'), findsOneWidget);
      expect(t.takeException(), isNull);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await unmount(t);
    });
  });
}
