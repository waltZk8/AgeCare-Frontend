import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as zone_data;

const helpChannel = 'agecare_help_v1';
const updatesChannel = 'agecare_updates_v1';
const inboxPayload = 'agecare-inbox';
const _alarmSound = RawResourceAndroidNotificationSound('agecare_help_alarm');

class PhoneNotice {
  const PhoneNotice(this.category, {this.title, this.body, this.group});

  final String category;
  final String? title, body, group;

  String? get chatTag {
    final value = group;
    return category == 'chat' &&
            value != null &&
            RegExp(r'^chat-[0-9a-f]{24}$').hasMatch(value)
        ? value
        : null;
  }
}

class LocalNotices {
  final plugin = FlutterLocalNotificationsPlugin();
  final _taps = StreamController<void>.broadcast();
  Future<void>? _initializing;
  bool openedFromInbox = false;
  bool get android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get supported =>
      android || (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS);
  Stream<void> get taps => _taps.stream;

  AndroidFlutterLocalNotificationsPlugin? get androidPlugin =>
      plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  Future<void> init() => _initializing ??= _init();

  Future<void> _init() async {
    if (!supported) return;
    zone_data.initializeTimeZones();
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('agecare_notification'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        if (response.payload == inboxPayload && !_taps.isClosed) {
          _taps.add(null);
        }
      },
    );
    if (!android) return;
    await androidPlugin
        ?.createNotificationChannel(const AndroidNotificationChannel(
      helpChannel,
      'Pedidos de ayuda',
      description: 'Avisos de ayuda de tus círculos.',
      importance: Importance.max,
      sound: _alarmSound,
      enableVibration: true,
      audioAttributesUsage: AudioAttributesUsage.alarm,
    ));
    await androidPlugin
        ?.createNotificationChannel(const AndroidNotificationChannel(
      updatesChannel,
      'Novedades de AgeCare',
      description: 'Mensajes y novedades de tus círculos.',
      importance: Importance.high,
    ));
    final launch = await plugin.getNotificationAppLaunchDetails();
    openedFromInbox = launch?.didNotificationLaunchApp == true &&
        launch?.notificationResponse?.payload == inboxPayload;
  }

  Future<void> showInbox(PhoneNotice notice) async {
    await init();
    if (!android) return;
    final help = notice.category == 'help';
    final tag = notice.chatTag;
    final body = notice.body ??
        switch (notice.category) {
          'help' =>
            'Pidieron ayuda en tu círculo. Abre AgeCare para consultar.',
          'activity_done' =>
            'Se marcó una actividad como realizada. Abre AgeCare para consultar.',
          'chat' => 'Recibiste un mensaje en el chat de tu círculo.',
          'memory' => 'Subieron una foto a Recuerdos.',
          'clinical_photo' => 'Subieron una foto clínica.',
          'document' => 'Agregaron un documento de salud.',
          'control' => 'Actualizaron un registro de la bitácora.',
          'routine' => 'Actualizaron una actividad de tu rutina.',
          'dose' => 'Hay una toma de medicamento por revisar.',
          'vital' => 'Hay una alerta de signo vital.',
          'fall' => 'Hay un aviso de caída.',
          'inquiry' => 'Hay una novedad en tus consultas del Marketplace.',
          _ => 'Tienes novedades. Abre AgeCare para consultar.',
        };
    await plugin.show(
      // FCM uses Android's notification ID 0 with a server-specified chat tag.
      id: tag != null ? 0 : (help ? 100 : 101),
      title: notice.title ?? 'AgeCare',
      body: body,
      payload: inboxPayload,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          help ? helpChannel : updatesChannel,
          help ? 'Pedidos de ayuda' : 'Novedades de AgeCare',
          importance: help ? Importance.max : Importance.high,
          priority: help ? Priority.max : Priority.high,
          sound: help ? _alarmSound : null,
          audioAttributesUsage: help
              ? AudioAttributesUsage.alarm
              : AudioAttributesUsage.notification,
          visibility: NotificationVisibility.private,
          tag: tag,
        ),
      ),
    );
  }

  Future<void> clearInbox() async {
    await init();
    if (!android) return;
    for (final notice in await plugin.getActiveNotifications()) {
      final id = notice.id;
      if (id != null &&
          [helpChannel, updatesChannel].contains(notice.channelId)) {
        await plugin.cancel(id: id, tag: notice.tag);
      }
    }
  }

  void dispose() => unawaited(_taps.close());
}

final localNoticesProvider = Provider<LocalNotices>((ref) {
  final notices = LocalNotices();
  ref.onDispose(notices.dispose);
  return notices;
});
