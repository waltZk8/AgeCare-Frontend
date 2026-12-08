import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/domain/enums.dart';
import '../../core/reminders/mobile_push.dart';
import '../../core/reminders/incoming_help.dart';
import '../../core/reminders/reminder_service.dart';
import '../../core/storage/device_storage.dart';
import '../auth/presentation/providers/session_provider.dart';
import '../patients/presentation/providers/patients_providers.dart';
import 'phone_push_settings.dart';

bool receivesPhoneNotices(RoleType? role) =>
    role == RoleType.family ||
    role == RoleType.caregiver ||
    role == RoleType.elder;

final _helpPermitted =
    FutureProvider.autoDispose<bool>((_) => AndroidIncomingHelp.permitted());

String phoneSetupLocation(String? patient) => Uri(
      path: '/phone-notices',
      queryParameters: patient == null ? null : {'circle': patient},
    ).toString();

String _offerKey(String owner) =>
    'agecare_phone_setup_v1_${Uri.encodeComponent(owner)}';
final _setupSeen = FutureProvider.autoDispose.family<bool, String>(
    (_, owner) async =>
        await deviceStorage.read(key: _offerKey(owner)) != null);

const _unreviewedWarning =
    'Si una alarma queda sin atender, este teléfono no mostrará un aviso sin revisar.';

typedef _Readiness = ({
  bool allowed,
  bool? exact,
  ReminderStatus? circle,
  bool missingUnreviewedNotice,
});

final _phoneState = FutureProvider.autoDispose
    .family<_Readiness, String?>((ref, patient) async {
  final reminders = ref.watch(reminderServiceProvider);
  final subscription = reminders.changes.listen((_) => ref.invalidateSelf());
  ref.onDispose(() => unawaited(subscription.cancel()));
  final result = await (
    reminders.port.allowed(),
    reminders.exactAllowed(),
    patient == null
        ? Future<ReminderStatus?>.value()
        : reminders.status(patient),
    reminders.unreviewedChannelEnabled(),
  ).wait;
  return (
    allowed: result.$1,
    exact: result.$2,
    circle: result.$3,
    missingUnreviewedNotice: result.$4 == false,
  );
});

class PhoneNoticeSummary extends ConsumerStatefulWidget {
  const PhoneNoticeSummary({super.key, this.patient, this.circleName});
  final String? patient;
  final String? circleName;

  @override
  ConsumerState<PhoneNoticeSummary> createState() => _PhoneNoticeSummaryState();
}

class _PhoneNoticeSummaryState extends ConsumerState<PhoneNoticeSummary>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(_phoneState(widget.patient));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _dismiss(String owner) async {
    try {
      await deviceStorage.write(key: _offerKey(owner), value: '1');
      if (mounted) ref.invalidate(_setupSeen(owner));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No pudimos guardar tu elección.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider).valueOrNull;
    if (user == null ||
        !user.canUseCircle ||
        !receivesPhoneNotices(user.profile)) {
      return const SizedBox.shrink();
    }
    final push = ref.watch(mobilePushProvider);
    final checked = ref.watch(_phoneState(widget.patient));
    final status = checked.when(
      data: (value) => _summary(value, push),
      error: (_, __) => 'Pendiente: comprobar los avisos.',
      loading: () => 'Comprobando los avisos…',
    );
    final offer = ref.watch(_setupSeen(user.id)).asData?.value == false;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Estado de avisos',
              style: Theme.of(context).textTheme.titleLarge),
          if (widget.circleName != null)
            Text('Círculo de ${widget.circleName}'),
          const SizedBox(height: 8),
          Text(status),
          if (checked.asData?.value.missingUnreviewedNotice == true)
            const Text(_unreviewedWarning),
          if (offer) ...[
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () {
                unawaited(_dismiss(user.id));
                context.push(phoneSetupLocation(widget.patient));
              },
              child: const Text('Preparar este teléfono'),
            ),
            TextButton(
              onPressed: () => _dismiss(user.id),
              child: const Text('Omitir por ahora'),
            ),
          ] else ...[
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => context.push(phoneSetupLocation(widget.patient)),
              child: const Text('Ver estado de avisos'),
            ),
          ],
        ]),
      ),
    );
  }

  String _summary(_Readiness value, MobilePush push) {
    if (!value.allowed) return 'Pendiente: permitir avisos en los ajustes.';
    if (value.circle == null) {
      return 'Selecciona un círculo para revisar sus recordatorios.';
    }
    if (value.circle?.enabled != true) {
      return 'Pendiente: activar recordatorios.';
    }
    if (value.exact == false) {
      return 'Pendiente: permitir hora exacta. Las alarmas pueden atrasarse y sonar una sola vez.';
    }
    if (push.permissionBlocked) {
      return 'Pendiente: permitir los avisos del teléfono.';
    }
    if (push.port.supported && !push.configured && !push.unavailable) {
      return 'Pendiente: comprobar los avisos del teléfono.';
    }
    if (push.configured && !push.preferred && !push.active) {
      return 'Pendiente: activar los avisos del teléfono.';
    }
    if (push.preferred && !push.active) {
      return 'Pendiente: comprobar los avisos del teléfono.';
    }
    if (value.circle?.scheduled == null) {
      return 'Pendiente: comprobar la programación.';
    }
    if (value.circle?.updated == false) {
      return 'Pendiente: actualizar la programación.';
    }
    if (value.circle?.scheduled == 0) return 'Sin recordatorios programados.';
    if (value.missingUnreviewedNotice) return 'Alarmas listas.';
    return widget.circleName == null
        ? 'Todo listo para este círculo'
        : 'Todo listo';
  }
}

class PhoneSetupScreen extends ConsumerStatefulWidget {
  const PhoneSetupScreen({super.key, this.initialPatient});
  final String? initialPatient;

  @override
  ConsumerState<PhoneSetupScreen> createState() => _PhoneSetupScreenState();
}

class _PhoneSetupScreenState extends ConsumerState<PhoneSetupScreen>
    with WidgetsBindingObserver {
  String? _patient;
  bool _busy = false;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    _patient = widget.initialPatient;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(_phoneState);
      ref.invalidate(_helpPermitted);
      ref.invalidate(helpEligibilityProvider);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _action(Future<void> Function() action,
      {String? message}) async {
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      await action();
      if (mounted) setState(() => _feedback = message);
    } catch (_) {
      if (mounted) {
        setState(() =>
            _feedback = 'No pudimos completar este paso. Puedes reintentar.');
      }
    } finally {
      if (mounted) {
        ref.invalidate(_phoneState);
        setState(() => _busy = false);
      }
    }
  }

  Widget _requirement(String label, bool ready,
          {Widget? action, String? hint}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label, style: Theme.of(context).textTheme.titleLarge),
          Text(ready ? 'Listo' : 'Pendiente'),
          if (hint != null) Text(hint),
          if (action != null) action,
        ]),
      );

  List<Widget> _lastUpdate(BuildContext context, ReminderStatus? status) {
    if (status?.enabled != true) return const [];
    final updated = status?.lastUpdated?.toLocal();
    if (updated == null) {
      return const [Text('Aún no se pudo confirmar una actualización.')];
    }
    final locale = MaterialLocalizations.of(context);
    final day = locale.formatShortDate(updated);
    final hour = locale.formatTimeOfDay(TimeOfDay.fromDateTime(updated));
    return [
      Text('Última actualización: $day · $hour'),
      if (DateTime.now().difference(updated) >= const Duration(hours: 6))
        const Text(
            'Han pasado 6 horas o más desde la última actualización. Abre AgeCare con conexión para actualizar los avisos.'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider).valueOrNull;
    final eligible = receivesPhoneNotices(user?.profile);
    final doctor = user?.profile == RoleType.doctor;
    final circles = ref.watch(myPatientsProvider);
    final items = (circles.valueOrNull ?? [])
        .where((circle) => receivesPhoneNotices(circle.role))
        .toList();
    final patient = items.any((item) => item.id == _patient)
        ? _patient
        : items.firstOrNull?.id;
    final status = eligible ? ref.watch(_phoneState(patient)) : null;
    final reminders = ref.read(reminderServiceProvider);
    final push = ref.watch(mobilePushProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Estado de avisos')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Preparar este teléfono',
                style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 16),
            if (doctor)
              ref.watch(helpEligibilityProvider).when(
                    loading: () => const Text(
                        'Comprobando permisos para pedidos de ayuda…'),
                    error: (_, __) => OutlinedButton(
                      onPressed: () => ref.invalidate(helpEligibilityProvider),
                      child: const Text(
                          'Reintentar consulta de permisos de ayuda'),
                    ),
                    data: (allowed) => allowed
                        ? _helpSetup(push, reminders)
                        : const Text(
                            'Un responsable de círculo puede habilitar tus pedidos de ayuda.'),
                  )
            else if (!eligible)
              const Text('Estos ajustes no se aplican a este perfil.')
            else ...[
              if (items.length > 1)
                DropdownButton<String>(
                  isExpanded: true,
                  value: patient,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _patient = value),
                  items: [
                    for (final circle in items)
                      DropdownMenuItem(
                          value: circle.id, child: Text(circle.fullName)),
                  ],
                ),
              status!.when(
                loading: () => const Text('Comprobando los avisos…'),
                error: (_, __) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('No pudimos comprobar los avisos.'),
                    OutlinedButton(
                      onPressed: () => ref.invalidate(_phoneState(patient)),
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
                data: (value) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _requirement(
                      'Permiso y canales de notificaciones',
                      value.allowed,
                      hint: value.missingUnreviewedNotice
                          ? _unreviewedWarning
                          : null,
                      action: value.allowed
                          ? null
                          : OutlinedButton(
                              onPressed: _busy
                                  ? null
                                  : () => _action(() async {
                                        if (!await reminders.port
                                            .permission()) {
                                          await reminders
                                              .openNotificationSettings();
                                        }
                                      }),
                              child: const Text('Permitir notificaciones'),
                            ),
                    ),
                    _requirement(
                      'Recordatorios del círculo',
                      value.circle?.enabled == true &&
                          value.allowed &&
                          value.circle?.updated != false,
                      hint: patient == null
                          ? circles.hasError
                              ? 'No pudimos comprobar tus círculos.'
                              : 'Elige un círculo cuando esté disponible.'
                          : value.circle?.updated == false
                              ? 'No pudimos actualizar la programación.'
                              : null,
                      action: patient == null && circles.hasError
                          ? OutlinedButton(
                              onPressed: () =>
                                  ref.invalidate(myPatientsProvider),
                              child: const Text('Reintentar círculos'))
                          : patient != null && value.circle?.enabled != true
                              ? OutlinedButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _action(() async {
                                            await reminders.enable(patient);
                                          }),
                                  child: const Text('Activar recordatorios'),
                                )
                              : null,
                    ),
                    ..._lastUpdate(context, value.circle),
                    if (patient != null &&
                        value.allowed &&
                        value.circle?.updated == false)
                      OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => _action(() async {
                                  await reminders.reconcile(patient);
                                }),
                        child: const Text('Reintentar programación'),
                      ),
                    if (value.exact != null)
                      _requirement(
                        'Hora exacta',
                        value.exact == true,
                        hint: value.exact == false
                            ? 'Las alarmas pueden atrasarse y sonar una sola vez.'
                            : null,
                        action: value.exact == true
                            ? null
                            : OutlinedButton(
                                onPressed: _busy
                                    ? null
                                    : () => _action(() async {
                                          await reminders.exactAllowed(
                                              ask: true);
                                        }),
                                child: const Text('Permitir hora exacta'),
                              ),
                      ),
                    if (push.port.supported &&
                        (push.configured ||
                            push.preferred ||
                            push.permissionBlocked))
                      _requirement(
                        'Avisos del teléfono',
                        push.active,
                        action: push.active ? null : const PhonePushSettings(),
                      ),
                    if (reminders.alarms != null)
                      FilledButton(
                        onPressed: _busy || !value.allowed
                            ? null
                            : () => _action(
                                  reminders.testAlarm,
                                  message: value.exact == true
                                      ? 'Prueba programada en unos segundos. Puedes apagar la pantalla.'
                                      : 'Prueba programada. Puede atrasarse y sonar una sola vez sin hora exacta.',
                                ),
                        child: const Text('Probar alarma'),
                      ),
                  ],
                ),
              ),
              if (user?.profile == RoleType.family ||
                  user?.profile == RoleType.caregiver)
                _helpSetup(push, reminders),
            ],
            if (_feedback != null)
              Semantics(liveRegion: true, child: Text(_feedback!)),
          ],
        ),
      ),
    );
  }

  Widget _helpSetup(MobilePush push, ReminderService reminders) {
    if (!push.port.supported) return const SizedBox.shrink();
    final permission = ref.watch(_helpPermitted);
    final ready = permission.asData?.value == true;
    return _requirement('Pedidos de ayuda', push.active && ready,
        hint: permission.isLoading
            ? 'Comprobando el canal y el volumen de alarmas…'
            : !ready
                ? 'Revisa el permiso de notificaciones, el canal de ayuda y el volumen de alarmas.'
                : 'La prueba es local. La recepción también depende de la conexión y del sistema.',
        action:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!push.active) const PhonePushSettings(),
          if (!ready && !permission.isLoading)
            TextButton(
                onPressed: _busy
                    ? null
                    : () => _action(reminders.openNotificationSettings),
                child: const Text('Revisar canal de ayuda')),
          OutlinedButton(
              onPressed: _busy || !ready
                  ? null
                  : () => _action(() async {
                        if (!await AndroidIncomingHelp.tryLocal()) {
                          throw StateError('Alarma no disponible');
                        }
                      }, message: 'Prueba local de ayuda iniciada.'),
              child: const Text('Probar alerta de ayuda')),
        ]));
  }
}
