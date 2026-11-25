import 'dart:async';

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../providers/core_providers.dart';
import 'local_notices.dart';

abstract interface class MobilePushPort {
  bool get supported;
  Future<bool> initialize();
  Future<bool> permission({required bool ask});
  Future<String?> token();
  Future<void> deleteToken();
  Stream<String> get refreshes;
  Stream<String> get foreground;
  Stream<void> get taps;
  Future<bool> openedInitially();
  Future<void> show(String category);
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
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> permission({required bool ask}) async =>
      await (ask
          ? local.androidPlugin?.requestNotificationsPermission()
          : local.androidPlugin?.areNotificationsEnabled()) ??
      false;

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
  Stream<String> get foreground => FirebaseMessaging.onMessage
      .map((message) => message.data['category'] as String? ?? 'update');
  @override
  Stream<void> get taps => FirebaseMessaging.onMessageOpenedApp.map((_) {});
  @override
  Future<bool> openedInitially() async =>
      await FirebaseMessaging.instance.getInitialMessage() != null;
  @override
  Future<void> show(String category) => local.showInbox(category);
  @override
  Future<void> clear() => local.clearInbox();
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
  static const _pendingDeletionMessage =
      'El borrado del registro sigue pendiente. Se reintentará al volver a la app.';
  static const _tokenLimit = Duration(seconds: 2);
  static const _logoutBudget = Duration(seconds: 2);
  Future<void> _tail = Future.value();
  Future<void>? _deletingToken;
  Future<bool>? _initializing;
  String? _owner, _registeredToken;
  bool _bound = false, _disposed = false;
  int _revision = 0;
  bool configured = false, active = false, busy = false, pendingTap = false;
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
          active = false;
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
          _subscriptions.add(port.foreground.listen((category) {
            if (!active || _owner == null) return;
            final revision = _revision;
            unawaited(_run(() async {
              if (!active || revision != _revision) return;
              refreshInbox();
              await port.show(category).catchError((Object _) {});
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
      configured = false;
      active = false;
      _registeredToken = null;
      message = null;
    }
    return _run(() async {
      final saved = await readOwner();
      if (revision != _revision) return;
      if (saved == _pendingTokenDeletion) {
        await _deletePendingToken();
      } else if (saved != null && saved != owner) {
        await saveOwner(_pendingTokenDeletion);
        try {
          await port.clear();
        } finally {
          await _deletePendingToken();
        }
      }
      if (owner == null || revision != _revision || !await _init()) return;
      if (revision != _revision) return;
      final available = await config();
      if (revision != _revision) return;
      configured = available;
      if (!configured) active = false;
      if (configured && saved == owner) {
        final allowed = await port.permission(ask: false);
        if (revision != _revision) return;
        if (allowed) {
          await _register(await _localToken(revision), revision);
        } else {
          await _remove(remote: true, revision: revision);
          if (revision == _revision) {
            message = 'El teléfono tiene desactivado el permiso de avisos.';
          }
        }
      }
    });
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

  Future<bool> _deletePendingToken() async {
    if (!await _init()) return false;
    // A Dart timeout does not cancel the SDK operation. Keep its future so
    // a retry can recognize late success and an activation can wait for it.
    final deletion = _deletingToken ?? _startTokenDeletion();
    try {
      await deletion.timeout(_tokenLimit);
    } catch (_) {
      return false;
    }
    await saveOwner(null);
    _deletingToken = null;
    if (message == _pendingDeletionMessage) message = null;
    return true;
  }

  Future<void> retryPendingDeletion() {
    if (!port.supported) return Future.value();
    return _run(() async {
      if (await readOwner() == _pendingTokenDeletion) {
        await _deletePendingToken();
      }
    });
  }

  Future<void> _register(String? token, int revision) async {
    if (revision != _revision) return;
    await _deletingToken?.timeout(_tokenLimit);
    if (revision != _revision) return;
    if (token == null) throw StateError('Avisos sin registro');
    if (_registeredToken != token) await register(token);
    if (revision != _revision) return;
    _registeredToken = token;
    active = true;
    message = null;
  }

  Future<void> enable() {
    final owner = _owner;
    final revision = _revision;
    return _run(() async {
      if (owner == null || !await _init() || revision != _revision) return;
      final available = await config();
      if (revision != _revision) return;
      configured = available;
      if (!configured) return;
      final allowed = await port.permission(ask: true);
      if (revision != _revision) return;
      if (!allowed) {
        active = false;
        message =
            'Permite los avisos en los ajustes del teléfono para activarlos.';
        return;
      }
      final saved = await readOwner();
      if (revision != _revision) return;
      // If activation stops partway through, a token may already exist.
      if (saved != owner) await saveOwner(_pendingTokenDeletion);
      final token = await _localToken(revision, explicit: true);
      await _register(token, revision);
      if (active && revision == _revision) await saveOwner(owner);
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
      await port.clear();
    }
  }

  Future<void> disable() {
    if (!port.supported) return Future.value();
    final hadRegistration = _registeredToken != null || active;
    final revision = ++_revision;
    active = false;
    _registeredToken = null;
    message = null;
    return _run(() async {
      final saved = await readOwner();
      if (revision != _revision) return;
      if (!hadRegistration && saved == null) {
        await port.clear();
        return;
      }
      await _remove(
          revision: revision,
          remote: _owner != null && (hadRegistration || saved == _owner));
    });
  }

  Future<void> prepareLogout() {
    if (!port.supported) return Future.value();
    final hadRegistration = active || _registeredToken != null;
    _owner = null;
    _bound = true;
    ++_revision;
    active = configured = false;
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
        await port.clear();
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

final mobilePushProvider = ChangeNotifierProvider<MobilePush>((ref) {
  const storage = FlutterSecureStorage();
  const ownerKey = 'agecare_mobile_push_owner_v1';
  const path = '/notifications/push';
  Future<Response<Map<String, dynamic>>> request(String method, String suffix,
      {Object? data}) async {
    final cancel = CancelToken();
    final timeout = Timer(const Duration(seconds: 5), cancel.cancel);
    try {
      return await ref
          .read(apiClientProvider)
          .dio
          .request<Map<String, dynamic>>(
            '$path/$suffix',
            data: data,
            cancelToken: cancel,
            options: Options(method: method),
          );
    } finally {
      timeout.cancel();
    }
  }

  return MobilePush(
    port: AndroidMobilePush(ref.read(localNoticesProvider)),
    config: () async =>
        (await request('GET', 'config')).data?['mobile_enabled'] == true,
    register: (token) async {
      await request('POST', 'devices',
          data: {'token': token, 'platform': 'android'});
    },
    unregister: () async {
      await request('DELETE', 'devices');
    },
    readOwner: () => storage.read(key: ownerKey),
    saveOwner: (owner) => owner == null
        ? storage.delete(key: ownerKey)
        : storage.write(key: ownerKey, value: owner),
    refreshInbox: () {},
  );
});
