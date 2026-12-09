import 'dart:async';

import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/providers/core_providers.dart';
import 'package:agecare_app/core/reminders/care_alarm.dart';
import 'package:agecare_app/core/reminders/local_notices.dart';
import 'package:agecare_app/core/reminders/mobile_push.dart';
import 'package:dio/dio.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

const _pendingDeletion = '!pending-token-deletion';
const _localChannel =
    MethodChannel('dexterous.com/flutter/local_notifications');

/// Puerto de prueba: registra eventos y deja controlar cada respuesta.
class _Port implements MobilePushPort {
  _Port(this.events);
  final List<String> events;
  final refreshes0 = StreamController<String>.broadcast();
  final messages = StreamController<PhoneNotice>.broadcast();
  final opened = StreamController<void>.broadcast();
  bool granted = true, ready = true;
  String? current = 'tok-1';

  @override
  bool get supported => true;
  @override
  Future<bool> initialize() async {
    events.add('init');
    return ready;
  }

  @override
  Future<bool> permission({required bool ask}) async {
    if (ask) events.add('permission');
    return granted;
  }

  @override
  Future<void> openNotificationSettings() async {}
  @override
  Future<String?> token() async => current;
  @override
  Future<void> deleteToken() async => events.add('delete-local');
  @override
  Stream<String> get refreshes => refreshes0.stream;
  @override
  Stream<PhoneNotice> get foreground => messages.stream;
  @override
  Stream<void> get taps => opened.stream;
  @override
  Future<bool> openedInitially() async => false;
  @override
  Future<void> show(PhoneNotice notice) async =>
      events.add('show:${notice.category}');
  @override
  Future<void> clear() async => events.add('clear');
}

class _Rig {
  _Rig() {
    port = _Port(events);
    push = MobilePush(
      port: port,
      config: () async => mobileEnabled,
      register: (token) async => events.add('register:$token'),
      unregister: () async => events.add('unregister'),
      readOwner: () async => saved,
      saveOwner: (value) async {
        saved = value;
        owners.add(value);
      },
      refreshInbox: () => events.add('refresh'),
    );
  }
  final events = <String>[];
  final owners = <String?>[];
  String? saved;
  bool mobileEnabled = true;
  late final _Port port;
  late final MobilePush push;

  int count(String event) => events.where((e) => e == event).length;
}

/// Simula los canales nativos de avisos locales y de alarmas de cuidado.
class _Native {
  final calls = <String>[];
  final args = <String, List<Object?>>{};
  final replies = <String, Object? Function(Object? arguments)>{};

  Object? handle(String prefix, MethodCall call, Object? fallback) {
    final key = '$prefix:${call.method}';
    calls.add(key);
    (args[key] ??= []).add(call.arguments);
    final reply = replies[key];
    return reply == null ? fallback : reply(call.arguments);
  }

  int count(String key) => calls.where((c) => c == key).length;
}

Map<String, Object?> _channel(String id, Importance importance) => {
      'id': id,
      'name': id,
      'description': null,
      'groupId': null,
      'showBadge': true,
      'importance': importance.value,
      'bypassDnd': false,
      'playSound': true,
      'enableLights': false,
      'enableVibration': false,
      'vibrationPattern': null,
      'ledColor': 0,
      'audioAttributesUsage': 5,
    };

_Native _installNative() {
  final native = _Native();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
      _localChannel,
      (call) async => native.handle(
          'local', call, call.method == 'initialize' ? true : null));
  messenger.setMockMethodCallHandler(
      AndroidCareAlarms.channel,
      (call) async => native.handle(
          'alarm',
          call,
          switch (call.method) {
            'tryLock' || 'permitted' || 'unreviewedChannelEnabled' => true,
            'phases' => <String, String>{},
            'pending' => <int>[],
            _ => null,
          }));
  addTearDown(() {
    messenger.setMockMethodCallHandler(_localChannel, null);
    messenger.setMockMethodCallHandler(AndroidCareAlarms.channel, null);
  });
  return native;
}

void _asAndroid() {
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  AndroidFlutterLocalNotificationsPlugin.registerWith();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('MobilePush', () {
    test('un dueño anterior distinto se retira antes de activar al nuevo',
        () async {
      final rig = _Rig()..saved = 'otra-cuenta';
      addTearDown(rig.push.dispose);
      await rig.push.bind('qa');
      expect(rig.owners, [_pendingDeletion, null]);
      expect(rig.events.indexOf('clear'),
          lessThan(rig.events.indexOf('delete-local')));
      expect(rig.saved, isNull);
      expect(rig.events.where((e) => e.startsWith('register')), isEmpty);
      expect(rig.push.preferred, isFalse);
      expect(rig.push.configured, isTrue);
      expect(rig.push.active, isFalse);
    });

    test('con la preferencia guardada registra el token del teléfono',
        () async {
      final rig = _Rig()..saved = 'qa';
      addTearDown(rig.push.dispose);
      await rig.push.bind('qa');
      expect(rig.events, containsAllInOrder(['init', 'register:tok-1']));
      expect(rig.push.active, isTrue);
      expect(rig.push.message, isNull);
      // Repetir el mismo dueño no vuelve a registrar.
      await rig.push.bind('qa');
      expect(rig.count('register:tok-1'), 1);
    });

    test('sin token no registra y pide revisar la conexión', () async {
      final rig = _Rig()
        ..saved = 'qa'
        ..port.current = null;
      addTearDown(rig.push.dispose);
      await rig.push.bind('qa');
      expect(rig.events.where((e) => e.startsWith('register')), isEmpty);
      expect(rig.push.active, isFalse);
      expect(rig.push.message, contains('Revisa tu conexión'));
    });

    test('si el teléfono no inicia el servicio avisa y reintenta al refrescar',
        () async {
      final rig = _Rig()
        ..saved = 'qa'
        ..port.ready = false;
      addTearDown(rig.push.dispose);
      await rig.push.bind('qa');
      expect(rig.push.message, 'No pudimos comprobar los avisos del teléfono.');
      expect(rig.push.active, isFalse);
      expect(rig.events.where((e) => e.startsWith('register')), isEmpty);

      rig.port.ready = true;
      await rig.push.bind('qa', refresh: true);
      expect(rig.push.message, isNull);
      expect(rig.push.active, isTrue);
      expect(rig.count('register:tok-1'), 1);
    });

    test('activar sin permiso conserva la elección y retira el registro',
        () async {
      final rig = _Rig();
      addTearDown(rig.push.dispose);
      await rig.push.bind('qa');
      rig.port.granted = false;
      await rig.push.enable();
      expect(rig.saved, '!blocked:qa');
      expect(rig.push.permissionBlocked, isTrue);
      expect(rig.push.preferred, isTrue);
      expect(rig.push.active, isFalse);
      expect(rig.events,
          containsAll(['permission', 'unregister', 'delete-local']));
      expect(rig.push.message, isNull);

      rig.port.granted = true;
      await rig.push.enable();
      expect(rig.push.permissionBlocked, isFalse);
      expect(rig.push.active, isTrue);
      expect(rig.saved, 'qa');
      expect(rig.owners.skip(1), [_pendingDeletion, 'qa']);
      expect(rig.events, contains('register:tok-1'));
    });

    test('con el permiso aún retirado no repite el retiro remoto al refrescar',
        () async {
      final rig = _Rig()
        ..saved = 'qa'
        ..port.granted = false;
      addTearDown(rig.push.dispose);
      await rig.push.bind('qa');
      expect(rig.saved, '!blocked:qa');
      expect(rig.push.permissionBlocked, isTrue);
      expect(rig.count('unregister'), 1);
      await rig.push.bind('qa', refresh: true);
      expect(rig.count('unregister'), 1);
      expect(rig.count('delete-local'), 1);
      expect(rig.push.message, isNull);
      expect(rig.push.active, isFalse);
    });

    test(
        'los errores de los flujos no tumban el servicio y sí se atienden '
        'renovación, aviso y toque', () async {
      final rig = _Rig()..saved = 'qa';
      addTearDown(rig.push.dispose);
      await rig.push.bind('qa');
      rig.port.refreshes0.addError(StateError('fallo del flujo'));
      rig.port.messages.addError(StateError('fallo del flujo'));
      rig.port.opened.addError(StateError('fallo del flujo'));
      await pumpEventQueue();
      expect(rig.push.active, isTrue);

      rig.port.refreshes0.add('tok-2');
      await pumpEventQueue();
      expect(rig.events, contains('register:tok-2'));

      rig.port.messages.add(const PhoneNotice('activity_done'));
      await pumpEventQueue();
      expect(rig.events, containsAllInOrder(['refresh', 'show:activity_done']));

      expect(rig.push.pendingTap, isFalse);
      final tapped = rig.push.taps.first;
      rig.port.opened.add(null);
      await tapped;
      expect(rig.push.pendingTap, isTrue);
    });

    test('cerrar sesión borra el token local y deja la bandeja limpia',
        () async {
      final rig = _Rig()..saved = 'qa';
      addTearDown(rig.push.dispose);
      await rig.push.bind('qa');
      await rig.push.prepareLogout();
      expect(rig.saved, isNull);
      expect(rig.events, containsAllInOrder(['clear', 'delete-local']));
      expect(rig.push.active, isFalse);
      expect(rig.push.configured, isFalse);
    });
  });

  group('proveedor y almacenamiento del dueño', () {
    test('guardar y borrar el dueño del aviso usa el almacén seguro', () async {
      expect(await readDevicePushOwner(), isNull);
      await saveDevicePushOwner('qa');
      expect(await readDevicePushOwner(), 'qa');
      await saveDevicePushOwner(null);
      expect(await readDevicePushOwner(), isNull);
    });

    test('el proveedor consulta la configuración y registra solo lo anunciado',
        () async {
      final seen = <RequestOptions>[];
      var config = <String, dynamic>{
        'mobile_enabled': true,
        'agenda_sync': true,
        'help_ring': false,
      };
      final dio = Dio();
      dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        seen.add(request);
        handler.resolve(Response(
            requestOptions: request,
            statusCode: 200,
            data: request.method == 'GET' ? config : <String, dynamic>{}));
      }));
      final client = ApiClient(dioClient: dio);
      final container = ProviderContainer(overrides: [
        apiClientProvider.overrideWithValue(client),
        localNoticesProvider.overrideWithValue(LocalNotices()),
      ]);
      addTearDown(container.dispose);
      addTearDown(client.dispose);
      final push = container.read(mobilePushProvider);

      expect(await push.config(), isTrue);
      expect(seen.last.method, 'GET');
      expect(seen.last.path, '/notifications/push/config');
      expect(seen.last.queryParameters,
          {'agenda_sync': true, 'help_alerts': true});
      await push.register('tok-qa');
      expect(seen.last.method, 'POST');
      expect(seen.last.path, '/notifications/push/devices');
      expect(seen.last.data,
          {'token': 'tok-qa', 'platform': 'android', 'agenda_sync': true});

      config = {'mobile_enabled': true, 'help_ring': true};
      expect(await push.config(), isTrue);
      await push.register('tok-qa');
      expect(seen.last.data,
          {'token': 'tok-qa', 'platform': 'android', 'help_ring': true});

      await push.unregister();
      expect(seen.last.method, 'DELETE');
      expect(seen.last.path, '/notifications/push/devices');

      config = {'mobile_enabled': false};
      expect(await push.config(), isFalse);

      await push.saveOwner('qa');
      expect(await push.readOwner(), 'qa');
      // El refresco de bandeja del proveedor es un gancho que la pantalla
      // reemplaza; invocarlo sin reemplazo no debe fallar.
      expect(push.refreshInbox, returnsNormally);
    });

    test('un error de red al consultar la configuración llega a quien llama',
        () async {
      final dio = Dio();
      dio.interceptors.add(InterceptorsWrapper(
          onRequest: (request, handler) => handler.reject(DioException(
              requestOptions: request,
              type: DioExceptionType.connectionError))));
      final client = ApiClient(dioClient: dio);
      final container = ProviderContainer(overrides: [
        apiClientProvider.overrideWithValue(client),
        localNoticesProvider.overrideWithValue(LocalNotices()),
      ]);
      addTearDown(container.dispose);
      addTearDown(client.dispose);
      await expectLater(
          container.read(mobilePushProvider).config(), throwsA(anything));
    });
  });

  group('AndroidMobilePush', () {
    test('fuera de Android no inicializa ni toca los canales nativos',
        () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final native = _installNative();
      final port = AndroidMobilePush(LocalNotices());
      expect(port.supported, isFalse);
      expect(await port.initialize(), isFalse);
      expect(native.calls, isEmpty);
    });

    test(
        'inicializar crea los canales de ayuda y novedades; sin Firebase falla',
        () async {
      _asAndroid();
      final native = _installNative();
      final port = AndroidMobilePush(LocalNotices());
      expect(port.supported, isTrue);
      expect(await port.initialize(), isFalse);
      expect(native.count('local:initialize'), 1);
      final created = (native.args['local:createNotificationChannel'] ?? [])
          .map((a) => (a as Map)['id']);
      expect(created, [helpChannel, updatesChannel]);
    });

    test('el permiso pide o consulta según corresponda y exige canales activos',
        () async {
      _asAndroid();
      final native = _installNative();
      native.replies['local:requestNotificationsPermission'] = (_) => true;
      native.replies['local:areNotificationsEnabled'] = (_) => true;
      var channels = <Map<String, Object?>>[
        _channel(helpChannel, Importance.max),
        _channel(updatesChannel, Importance.high),
        _channel('otro_canal', Importance.none),
      ];
      native.replies['local:getNotificationChannels'] = (_) => channels;
      final port = AndroidMobilePush(LocalNotices());

      expect(await port.permission(ask: true), isTrue);
      expect(native.count('local:requestNotificationsPermission'), 1);
      expect(native.count('local:areNotificationsEnabled'), 0);
      expect(await port.permission(ask: false), isTrue);
      expect(native.count('local:areNotificationsEnabled'), 1);

      channels = [
        _channel(helpChannel, Importance.none),
        _channel(updatesChannel, Importance.high),
      ];
      expect(await port.permission(ask: false), isFalse);
      channels = [
        _channel(helpChannel, Importance.max),
        _channel(updatesChannel, Importance.none),
      ];
      expect(await port.permission(ask: false), isFalse);
    });

    test('un permiso denegado no consulta los canales', () async {
      _asAndroid();
      final native = _installNative();
      native.replies['local:requestNotificationsPermission'] = (_) => false;
      final port = AndroidMobilePush(LocalNotices());
      expect(await port.permission(ask: true), isFalse);
      expect(native.count('local:getNotificationChannels'), 0);
    });

    test('si Android no responde el permiso o los canales lanza un error',
        () async {
      _asAndroid();
      final native = _installNative();
      final port = AndroidMobilePush(LocalNotices());
      // Sin respuesta sobre el permiso.
      await expectLater(port.permission(ask: false), throwsStateError);
      // Permiso concedido, pero sin lista de canales.
      native.replies['local:areNotificationsEnabled'] = (_) => true;
      await expectLater(
          port.permission(ask: false),
          throwsA(isA<StateError>().having(
              (e) => e.message, 'mensaje', contains('canales de avisos'))));
    });

    test('abrir los ajustes falla con un mensaje si Android no los abre',
        () async {
      _asAndroid();
      final native = _installNative();
      final port = AndroidMobilePush(LocalNotices());
      native.replies['local:openAppNotificationSettings'] = (_) => true;
      await port.openNotificationSettings();
      native.replies['local:openAppNotificationSettings'] = (_) => false;
      await expectLater(
          port.openNotificationSettings(),
          throwsA(isA<StateError>().having(
              (e) => e.message, 'mensaje', contains('ajustes de avisos'))));
    });

    test('mostrar usa el canal de ayuda o el de novedades según la categoría',
        () async {
      _asAndroid();
      final native = _installNative();
      final port = AndroidMobilePush(LocalNotices());
      await port.show(const PhoneNotice('help'));
      await port.show(const PhoneNotice('activity_done'));
      final shown = (native.args['local:show'] ?? []).cast<Map>();
      expect(shown.map((a) => a['id']), [100, 101]);
      expect(shown.map((a) => a['payload']), everyElement(inboxPayload));
      expect(shown.first['body'], contains('Pidieron ayuda'));
      expect(shown.last['body'], contains('actividad como realizada'));
    });

    test('el chat local conserva el texto FCM y reemplaza por círculo',
        () async {
      _asAndroid();
      final native = _installNative();
      final port = AndroidMobilePush(LocalNotices());
      const first = 'chat-0123456789abcdef01234567';
      const second = 'chat-0123456789abcdef01234568';
      for (final (body, group) in [
        ('hola', first),
        ('gracias', first),
        ('buenas', second)
      ]) {
        final notice = AndroidMobilePush.phoneNoticeFromRemote(RemoteMessage(
          data: {'category': 'chat', 'group': group},
          notification:
              RemoteNotification(title: 'Cuidadora Camila', body: body),
        ));
        await port.show(notice);
      }
      final messages = native.args['local:show']!.cast<Map>();
      expect(messages.map((a) => a['title']), everyElement('Cuidadora Camila'));
      expect(messages.map((a) => a['body']), ['hola', 'gracias', 'buenas']);
      expect(messages.map((a) => a['id']), everyElement(0));
      expect(messages.map((a) => a['platformSpecifics']['tag']),
          [first, first, second]);
      expect(messages.map((a) => a['payload']), everyElement(inboxPayload));
    });

    test('limpiar solo cancela los avisos de ayuda y novedades de AgeCare',
        () async {
      _asAndroid();
      final native = _installNative();
      native.replies['local:getActiveNotifications'] = (_) => [
            {'id': 100, 'channelId': helpChannel},
            {'id': 5, 'channelId': 'canal_ajeno'},
            {'id': 101, 'channelId': updatesChannel, 'tag': 'grupo'},
          ];
      await AndroidMobilePush(LocalNotices()).clear();
      final cancelled = (native.args['local:cancel'] ?? []).cast<Map>();
      expect(cancelled.map((a) => a['id']), [100, 101]);
      expect(cancelled.last['tag'], 'grupo');
    });
  });

  group('backgroundAgendaHint', () {
    test('un cambio de agenda sin credencial toma el candado y no encola nada',
        () async {
      _asAndroid();
      final native = _installNative();
      await backgroundAgendaHint(
          const RemoteMessage(data: {'category': 'agenda_changed'}));
      expect(native.calls, ['alarm:tryLock', 'alarm:unlock']);
    });

    test('un timbre de ayuda con ticket inválido se ignora sin usar el candado',
        () async {
      _asAndroid();
      final native = _installNative();
      await backgroundAgendaHint(const RemoteMessage(
          data: {'category': 'help_ring', 'ticket': 'corto'}));
      await backgroundAgendaHint(const RemoteMessage(
          data: {'category': 'help_ring', 'ticket': 12345}));
      expect(native.calls, isEmpty);
    });

    test('otras categorías y otras plataformas no hacen nada', () async {
      _asAndroid();
      final native = _installNative();
      await backgroundAgendaHint(
          const RemoteMessage(data: {'category': 'novedad'}));
      await backgroundAgendaHint(const RemoteMessage());
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await backgroundAgendaHint(
          const RemoteMessage(data: {'category': 'agenda_changed'}));
      expect(native.calls, isEmpty);
    });
  });
}
