import 'dart:async';

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/core_providers.dart';
import '../storage/device_storage.dart';
import 'local_notices.dart';
import 'incoming_help.dart';
import 'reminder_work.dart';

const _agendaChanged = 'agenda_changed';

@pragma('vm:entry-point')
Future<void> backgroundAgendaHint(RemoteMessage message) async {
  if (message.data['category'] == _agendaChanged) {
    await enqueueReminderHint();
  } else if (message.data['category'] == 'help_ring') {
    await receiveHelpRing(message.data, readDevicePushOwner);
  }
}

abstract interface class MobilePushPort {
  bool get supported;
  Future<bool> initialize();
  Future<bool> permission({required bool ask});
  Future<void> openNotificationSettings();
  Future<String?> token();
  Future<void> deleteToken();
  Stream<String> get refreshes;
  Stream<PhoneNotice> get foreground;
  Stream<void> get taps;
  Future<bool> openedInitially();
  Future<void> show(PhoneNotice notice);
  Future<void> clear();
}

class AndroidMobilePush implements MobilePushPort {
  AndroidMobilePush(this.local);
  final LocalNotices local;
  @override
  bool get supported => local.android;

  @override
  Future<bool> initialize() async {
    if (!supported) return false;
    await local.init();
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(backgroundAgendaHint);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> permission({required bool ask}) async {
    await local.init();
    final plugin = local.androidPlugin!;
    final allowed = await (ask
        ? plugin.requestNotificationsPermission()
        : plugin.areNotificationsEnabled());
    if (allowed == null) {
      throw StateError('No se pudo leer el permiso de avisos.');
    }
    if (!allowed) return false;
    final channels = await plugin.getNotificationChannels();
    if (channels == null) {
      throw StateError('No se pudieron leer los canales de avisos.');
    }
    return !channels.any((channel) =>
        (channel.id == helpChannel || channel.id == updatesChannel) &&
        channel.importance == Importance.none);
  }

  @override
  Future<void> openNotificationSettings() async {
    if (await local.plugin.openAppNotificationSettings() != true) {
      throw StateError('No se pudieron abrir los ajustes de avisos.');
    }
  }

  @override
  Future<String?> token() async {
    await FirebaseMessaging.instance.setAutoInitEnabled(true);
    // HTTP v1 direcciona con message.token. register() entrega un FID.
    // ignore: deprecated_member_use
    return FirebaseMessaging.instance.getToken();
  }

  @override
  Future<void> deleteToken() async {
    await FirebaseMessaging.instance.setAutoInitEnabled(false);
    // ignore: deprecated_member_use
    await FirebaseMessaging.instance.deleteToken();
  }

  @override
  // ignore: deprecated_member_use
  Stream<String> get refreshes => FirebaseMessaging.instance.onTokenRefresh;
  @override
  Stream<PhoneNotice> get foreground =>
      FirebaseMessaging.onMessage.where((message) {
        final category = message.data['category'];
        if (category != _agendaChanged && category != 'help_ring') return true;
        unawaited(backgroundAgendaHint(message));
        return false;
      }).map(phoneNoticeFromRemote);
  static PhoneNotice phoneNoticeFromRemote(RemoteMessage message) =>
      PhoneNotice(
        message.data['category'] as String? ?? 'update',
        title: message.notification?.title,
        body: message.notification?.body,
        group: message.data['group'] as String?,
      );

  @override
  Stream<void> get taps => FirebaseMessaging.onMessageOpenedApp.map((_) {});
  @override
  Future<bool> openedInitially() async =>
      await FirebaseMessaging.instance.getInitialMessage() != null;
  @override
  Future<void> show(PhoneNotice notice) => local.showInbox(notice);
  @override
  Future<void> clear() async {
    try {
      await AndroidIncomingHelp.clear();
    } finally {
      await local.clearInbox();
    }
  }
}

typedef PushConfig = Future<bool> Function();
typedef PushRegister = Future<void> Function(String token);

class MobilePush extends ChangeNotifier {
  MobilePush(
      {required this.port,
      required this.config,
      required this.register,
      required this.unregister,
      required this.readOwner,
      required this.saveOwner,
      required this.refreshInbox});

  final MobilePushPort port;
  final PushConfig config;
  final PushRegister register;
  final Future<void> Function() unregister;
  final Future<String?> Function() readOwner;
  final Future<void> Function(String?) saveOwner;
  VoidCallback refreshInbox;
  final _taps = StreamController<void>.broadcast();
  final _subscriptions = <StreamSubscription<dynamic>>[];
  // The existing storage key holds a user UUID or this device-level marker.
  static const _pendingTokenDeletion = '!pending-token-deletion';
  static String _blockedOwner(String owner) => '!blocked:$owner';
  static const _pendingDeletionMessage =
      'El borrado del registro sigue pendiente. Se reintentará al volver a la app.';
  static const _tokenLimit = Duration(seconds: 2);
  static const _logoutBudget = Duration(seconds: 2);
  Future<void> _tail = Future.value();
  Future<void> _noticeTail = Future.value();
  Future<void>? _deletingToken;
  Future<bool>? _initializing;
  String? _owner, _registeredToken;
  bool _bound = false, _disposed = false;
  int _revision = 0;
  bool? _available;
  bool _allowed = false;
  bool _blockedRemovalComplete = false;
  bool preferred = false, permissionBlocked = false;
  bool busy = false, pendingTap = false;
  bool get configured => _available == true;
  bool get unavailable => _available == false;
  bool get active => configured && _canReceive && _registeredToken != null;
  bool get _canReceive => preferred && _allowed && !unavailable;
  String? message;
  Stream<void> get taps => _taps.stream;

  void _update() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _run(Future<void> Function() operation,
      {bool logoutCleanup = false}) {
    final revision = _revision;
    final work = _tail.then((_) async {
      if (_disposed || (!logoutCleanup && revision != _revision)) return;
      busy = true;
      _update();
      try {
        await operation();
      } catch (_) {
        if (revision == _revision && !logoutCleanup) {
          _registeredToken = null;
          message =
              'No pudimos confirmar los avisos del teléfono. Revisa tu conexión.';
        }
      } finally {
        busy = false;
        _update();
      }
    });
    _tail = work;
    return work;
  }

  Future<void> _localNotice(Future<void> Function() operation) {
    final result = _noticeTail.then((_) => operation());
    _noticeTail =
        result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<void> clearSystemInbox() => _clearInbox();

  Future<void> _clearInbox() => _localNotice(port.clear);

  void openInbox() {
    pendingTap = true;
    if (!_taps.isClosed) _taps.add(null);
  }

  Future<bool> _init() => _initializing ??= () async {
        try {
          if (!await port.initialize() || _disposed) return false;
          _subscriptions.add(port.refreshes.listen((token) {
            final revision = _revision;
            if (_owner == null || !active) return;
            unawaited(_run(() async {
              if (revision == _revision &&
                  await readOwner() == _owner &&
                  await port.permission(ask: false)) {
                await _register(token, revision);
              }
            }));
          }, onError: (Object _) {}));
          _subscriptions.add(port.foreground.listen((notice) {
            if (!_canReceive || _owner == null) return;
            final revision = _revision;
            unawaited(_localNotice(() async {
              if (_disposed || !_canReceive || revision != _revision) return;
              refreshInbox();
              await port.show(notice).catchError((Object _) {});
            }));
          }, onError: (Object _) {}));
          _subscriptions.add(
              port.taps.listen((_) => openInbox(), onError: (Object _) {}));
          final opened = await Future<bool>.sync(port.openedInitially)
              .timeout(_tokenLimit, onTimeout: () => false)
              .catchError((Object _) => false);
          if (opened && !_disposed) openInbox();
          return true;
        } catch (_) {
          return false;
        }
      }()
          .then((ready) {
        if (!ready) _initializing = null;
        return ready;
      });

  Future<void> bind(String? owner, {bool refresh = false}) {
    if (!port.supported) return Future.value();
    if (_bound && _owner == owner && !refresh) return Future.value();
    final changed = _owner != owner || !_bound;
    _bound = true;
    _owner = owner;
    final revision = changed ? ++_revision : _revision;
    if (changed) {
      _available = null;
      preferred = permissionBlocked = _allowed = false;
      _blockedRemovalComplete = false;
      _registeredToken = null;
      message = null;
    }
    return _run(() async {
      final saved = await readOwner();
      if (revision != _revision) return;
      final suspended = owner != null && saved == _blockedOwner(owner);
      preferred = owner != null && (saved == owner || suspended);
      if (saved == _pendingTokenDeletion) {
        await _deletePendingToken();
      } else if (saved != null && !preferred) {
        await saveOwner(_pendingTokenDeletion);
        try {
          await _clearInbox();
        } finally {
          await _deletePendingToken();
        }
      }
      if (owner == null || revision != _revision) return;
      if (preferred) {
        final allowed = await port.permission(ask: false);
        if (revision != _revision) return;
        _allowed = allowed && !suspended;
        permissionBlocked = !allowed;
        if (!allowed || suspended) {
          await _suspendRegistration(owner, revision, saved: suspended);
          if (!allowed || !_blockedRemovalComplete || revision != _revision) {
            return;
          }
          _allowed = true;
        }
      }
      if (!await _init()) {
        if (preferred && revision == _revision) {
          _registeredToken = null;
          message = 'No pudimos comprobar los avisos del teléfono.';
        }
        return;
      }
      if (revision != _revision) return;
      final available = await config();
      if (revision != _revision) return;
      _available = available;
      message = null;
      if (available && preferred) {
        await _register(await _localToken(revision), revision);
        if (suspended && revision == _revision) {
          await saveOwner(owner);
          _blockedRemovalComplete = false;
        }
      } else if (!available) {
        _registeredToken = null;
      }
    });
  }

  Future<void> _suspendRegistration(String owner, int revision,
      {bool saved = false}) async {
    _registeredToken = null;
    _update();
    try {
      if (!saved) await saveOwner(_blockedOwner(owner));
    } finally {
      if (revision == _revision) await _withdrawBlockedRegistration(revision);
    }
  }

  Future<void> _withdrawBlockedRegistration(int revision) async {
    if (_blockedRemovalComplete) {
      message = null;
      return;
    }
    var removed = false;
    try {
      await unregister();
      removed = true;
    } catch (_) {
      // Keep the suspended owner so the remote removal can be retried.
    }
    if (revision != _revision) return;
    final deleted = await _deleteLocalToken();
    if (revision != _revision) return;
    _blockedRemovalComplete = removed && deleted;
    message = _blockedRemovalComplete ? null : _pendingDeletionMessage;
    await _clearInbox();
  }

  Future<String?> _localToken(int revision, {bool explicit = false}) async {
    final deletion = _deletingToken;
    if (deletion != null && explicit) {
      // Activate only once any in-flight deletion has settled, even if it failed.
      await deletion
          .then<void>((_) {}, onError: (Object _, StackTrace __) {})
          .timeout(_tokenLimit);
      _deletingToken = null;
    } else {
      await deletion?.timeout(_tokenLimit);
    }
    if (revision != _revision) return null;
    return port.token().timeout(_tokenLimit);
  }

  Future<void> _startTokenDeletion() {
    final deletion = _deletingToken = Future.sync(port.deleteToken);
    unawaited(deletion.then<void>((_) {}, onError: (Object _, StackTrace __) {
      if (identical(_deletingToken, deletion)) _deletingToken = null;
    }));
    return deletion;
  }

  Future<bool> _deleteLocalToken() async {
    if (!await _init()) return false;
    // A Dart timeout does not cancel the SDK operation. Keep its future so
    // a retry can recognize late success and an activation can wait for it.
    final deletion = _deletingToken ?? _startTokenDeletion();
    try {
      await deletion.timeout(_tokenLimit);
    } catch (_) {
      return false;
    }
    _deletingToken = null;
    return true;
  }

  Future<bool> _deletePendingToken() async {
    if (!await _deleteLocalToken()) return false;
    await saveOwner(null);
    if (message == _pendingDeletionMessage) message = null;
    return true;
  }

  Future<void> _register(String? token, int revision) async {
    if (revision != _revision) return;
    await _deletingToken?.timeout(_tokenLimit);
    if (revision != _revision) return;
    if (token == null) throw StateError('Avisos sin registro');
    if (_registeredToken != token) await register(token);
    if (revision != _revision) return;
    _registeredToken = token;
    message = null;
  }

  Future<void> enable() {
    final owner = _owner;
    final revision = _revision;
    return _run(() async {
      if (owner == null || !await _init() || revision != _revision) return;
      final available = await config();
      if (revision != _revision) return;
      _available = available;
      if (!configured) return;
      final allowed = await port.permission(ask: true);
      if (revision != _revision) return;
      _allowed = allowed;
      permissionBlocked = !allowed;
      if (!allowed) {
        preferred = true;
        await _suspendRegistration(owner, revision);
        return;
      }
      final saved = await readOwner();
      if (revision != _revision) return;
      // If activation stops partway through, a token may already exist.
      if (saved != owner) await saveOwner(_pendingTokenDeletion);
      final token = await _localToken(revision, explicit: true);
      await _register(token, revision);
      if (revision == _revision) {
        await saveOwner(owner);
        preferred = true;
        _blockedRemovalComplete = false;
      }
    });
  }

  Future<void> _remove({required bool remote, required int revision}) async {
    if (revision != _revision) return;
    await saveOwner(_pendingTokenDeletion);
    if (remote && revision == _revision) {
      try {
        await unregister();
      } catch (_) {
        // The Firebase deletion can still invalidate the token.
      }
    }
    if (revision != _revision) return;
    try {
      final deleted = await _deletePendingToken();
      if (!deleted && revision == _revision) {
        message = _pendingDeletionMessage;
      }
    } finally {
      await _clearInbox();
    }
  }

  Future<void> disable() {
    if (!port.supported) return Future.value();
    final hadRegistration = _registeredToken != null || preferred;
    final revision = ++_revision;
    preferred = permissionBlocked = _allowed = false;
    _blockedRemovalComplete = false;
    _registeredToken = null;
    message = null;
    return _run(() async {
      final saved = await readOwner();
      if (revision != _revision) return;
      if (!hadRegistration && saved == null) {
        await _clearInbox();
        return;
      }
      await _remove(
          revision: revision,
          remote: _owner != null && (hadRegistration || saved == _owner));
    });
  }

  Future<void> prepareLogout() {
    if (!port.supported) return Future.value();
    final hadRegistration = preferred || _registeredToken != null;
    _owner = null;
    _bound = true;
    ++_revision;
    preferred = permissionBlocked = _allowed = false;
    _available = null;
    _blockedRemovalComplete = false;
    _registeredToken = null;
    pendingTap = false;
    message = null;
    _update();

    final cleanup = _run(() async {
      final saved = await readOwner();
      final removeLocal = hadRegistration || saved != null;
      if (removeLocal && saved != _pendingTokenDeletion) {
        await saveOwner(_pendingTokenDeletion);
      }
      try {
        await _clearInbox();
      } finally {
        if (removeLocal) await _deletePendingToken();
      }
    }, logoutCleanup: true);
    // Server logout revokes the session family and its device records.
    return cleanup.timeout(_logoutBudget, onTimeout: () {});
  }

  @override
  void dispose() {
    _disposed = true;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_taps.close());
    super.dispose();
  }
}

const _pushOwnerKey = 'agecare_mobile_push_owner_v1';

Future<String?> readDevicePushOwner() => deviceStorage.read(key: _pushOwnerKey);

Future<void> saveDevicePushOwner(String? owner) => owner == null
    ? deviceStorage.delete(key: _pushOwnerKey)
    : deviceStorage.write(key: _pushOwnerKey, value: owner);

final mobilePushProvider = ChangeNotifierProvider<MobilePush>((ref) {
  const path = '/notifications/push';
  var supportsAgenda = false;
  var supportsHelpRing = false;
  Future<Response<Map<String, dynamic>>> request(String method, String suffix,
      {Object? data, Map<String, dynamic>? query}) async {
    final cancel = CancelToken();
    final timeout = Timer(const Duration(seconds: 5), cancel.cancel);
    try {
      return await ref
          .read(apiClientProvider)
          .dio
          .request<Map<String, dynamic>>(
            '$path/$suffix',
            data: data,
            queryParameters: query,
            cancelToken: cancel,
            options: Options(method: method),
          );
    } finally {
      timeout.cancel();
    }
  }

  return MobilePush(
    port: AndroidMobilePush(ref.read(localNoticesProvider)),
    config: () async {
      final data = (await request('GET', 'config',
              query: {'agenda_sync': true, 'help_alerts': true}))
          .data;
      supportsAgenda = data?['agenda_sync'] == true;
      supportsHelpRing = data?['help_ring'] == true;
      return data?['mobile_enabled'] == true;
    },
    register: (token) async {
      await request('POST', 'devices', data: {
        'token': token,
        'platform': 'android',
        if (supportsAgenda) 'agenda_sync': true,
        if (supportsHelpRing) 'help_ring': true,
      });
    },
    unregister: () async {
      await request('DELETE', 'devices');
    },
    readOwner: readDevicePushOwner,
    saveOwner: saveDevicePushOwner,
    refreshInbox: () {},
  );
});
