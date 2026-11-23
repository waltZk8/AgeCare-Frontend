import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/domain/enums.dart';
import '../../core/network/api_exception.dart';
import '../auth/presentation/providers/session_provider.dart';
import '../patients/domain/patient_model.dart';
import '../patients/presentation/providers/patients_providers.dart';
import '../patients/presentation/screens/create_patient_screen.dart';
import 'family_scan.dart';
import 'pairing_repository.dart';
import 'pairing_widgets.dart';
import 'pending_family_pairing.dart';

const familyConnectPath = '/family-connect';

final _ownedCircles =
    FutureProvider.autoDispose<List<PatientModel>>((ref) async {
  final user = ref.watch(sessionProvider).valueOrNull;
  if (user?.profile != RoleType.family || user?.canUseCircle != true) return [];
  final repository = ref.watch(patientsRepositoryProvider);
  final owned = <PatientModel>[];
  for (var page = 1;; page++) {
    final batch = await repository.listMyPatients(page: page);
    owned.addAll(batch.where((p) => p.isOwner && p.role == RoleType.family));
    if (batch.length < 20) return owned;
  }
});

class FamilyConnectScreen extends ConsumerStatefulWidget {
  const FamilyConnectScreen({super.key});
  @override
  ConsumerState<FamilyConnectScreen> createState() => _FamilyConnectState();
}

class _FamilyConnectState extends ConsumerState<FamilyConnectScreen>
    with WidgetsBindingObserver {
  final _cancel = CancelToken();
  PatientModel? _selected;
  bool _scanned = false;
  bool _chooseCircle = false;
  bool _busy = false;
  bool _success = false;
  bool _invalidScan = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (ref.read(pendingFamilyProvider) != FamilyQrState.pending) return;
    final pending = ref.read(pendingFamilyProvider.notifier);
    if (state == AppLifecycleState.detached) pending.expire();
    if (state == AppLifecycleState.resumed) pending.currentCode();
  }

  void _scan(String? code) {
    final pending = ref.read(pendingFamilyProvider.notifier);
    if (_invalidScan ||
        _busy ||
        ref.read(pendingFamilyProvider) == FamilyQrState.pending) {
      return;
    }
    if (code == null) {
      setState(() => _invalidScan = true);
      return;
    }
    _scanned = true;
    pending.remember(code);
    final selected = _selected;
    if (selected != null) _connect(selected);
  }

  Future<void> _connect(PatientModel patient) async {
    if (_busy) return;
    final pending = ref.read(pendingFamilyProvider.notifier);
    final code = pending.currentCode();
    setState(() {
      _selected = patient;
      _busy = code != null;
      _error = null;
    });
    if (code == null) return;
    try {
      await ref
          .read(pairingRepositoryProvider)
          .claimDevice(patient.id, code, _cancel);
      if (!mounted) return;
      pending.clear();
      setState(() => _success = true);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.code == 'INVALID_PAIRING' || error.statusCode == 410) {
        pending.expire();
      } else {
        setState(() => _error = switch (error) {
              ApiException(code: 'PAIRING_DISABLED') =>
                'La vinculación por QR no está disponible por ahora.',
              ApiException(statusCode: 0) =>
                'Sin conexión. Revisa tu internet y vuelve a intentarlo.',
              ApiException(statusCode: 429) =>
                'Alcanzaste el límite de intentos. Espera unos minutos antes de reintentar.',
              ApiException(statusCode: 409) =>
                'Ya hay una vinculación. Comprueba si tu familiar está conectado a otro círculo o si este círculo ya tiene un adulto mayor.',
              ApiException(statusCode: 403 || 404) =>
                'Solo la persona dueña de un círculo activo puede vincularlo. Revisa el círculo elegido.',
              _ =>
                'No pudimos confirmar la conexión. Revisa la tablet de tu familiar.',
            });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'No pudimos confirmar la conexión. Revisa la tablet de tu familiar.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancel.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(pendingFamilyProvider);
    final creating = ref.watch(
        createPatientControllerProvider.select((value) => value.isLoading));
    final selected = _selected;
    void leave() => context.go('/shell');
    final waiting = _busy || creating;
    Widget? page;
    if (_success) {
      page = PairingPage(title: 'Familiar conectado', onBack: leave, children: [
        PairingMessage('¡Listo! ${selected!.fullName} ya está conectado'),
        PairingButton('Volver al inicio', leave),
      ]);
    } else if (_busy) {
      page = const PairingPage(title: 'Vinculación', onBack: null, children: [
        PairingMessage('Conectando a tu familiar...'),
      ]);
    } else if (status != FamilyQrState.pending && !creating) {
      page = PairingPage(
          title: 'Escanear el QR de mi familiar',
          onBack: leave,
          children: [
            if (status == FamilyQrState.expired)
              const PairingMessage(expiredNotice),
            const PairingMessage(
                'Apunta al QR que muestra la tablet de tu familiar.'),
            if (_invalidScan) ...[
              const PairingMessage(
                  'Este QR no corresponde a la tablet de tu familiar.'),
              PairingButton('Volver a escanear',
                  () => setState(() => _invalidScan = false)),
            ] else
              FamilyQrCamera(onScan: _scan),
          ]);
    } else if (selected != null) {
      page = PairingPage(
          title: 'Conectar a ${selected.fullName}',
          onBack: leave,
          children: [
            if (_error != null) PairingMessage(_error!),
            PairingButton('Reintentar con ${selected.fullName}',
                () => _connect(selected)),
            PairingButton(
                'Elegir otro círculo',
                () => setState(() {
                      _selected = null;
                      _chooseCircle = true;
                    })),
          ]);
    } else if (_chooseCircle) {
      page = PairingPage(
          title: 'Elige tu círculo',
          onBack: () => setState(() => _chooseCircle = false),
          children: ref.watch(_ownedCircles).when(
                loading: () => [const PairingMessage('Buscando tus círculos…')],
                error: (_, __) => [
                  const PairingMessage(
                      'No pudimos cargar tus círculos. Revisa tu conexión.'),
                  PairingButton(
                      'Reintentar', () => ref.invalidate(_ownedCircles))
                ],
                data: (items) => [
                  PairingMessage(items.isEmpty
                      ? 'Todavía no tienes círculos propios.'
                      : 'Selecciona el círculo de tu familiar. Si ya usa una tablet vinculada, se cerrará la sesión anterior.'),
                  for (final patient in items)
                    PairingButton(patient.fullName, () => _connect(patient)),
                ],
              ));
    }
    return PopScope(
        canPop: !waiting,
        child: Stack(fit: StackFit.expand, children: [
          if (_scanned && selected == null)
            Offstage(
                offstage: page != null,
                child: ExcludeFocus(
                    excluding: page != null,
                    child: CreatePatientScreen(
                        onCreated: _connect,
                        onExistingCircle: () =>
                            setState(() => _chooseCircle = true)))),
          if (page != null) page,
        ]));
  }
}
