import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/domain/enums.dart';
import '../../../../core/providers/core_providers.dart';
import '../../data/patients_repository.dart';
import '../../domain/patient_model.dart';
import '../../../auth/presentation/providers/session_provider.dart';

final patientsRepositoryProvider = Provider<PatientsRepository>((ref) {
  return PatientsRepository(apiClient: ref.watch(apiClientProvider));
});

/// La página se reinicia cuando cambia la identidad de la sesión.
final patientPageProvider = StateProvider.autoDispose<int>((ref) {
  ref.watch(sessionProvider.select((value) => value.valueOrNull?.id));
  return 1;
});

final myPatientsProvider =
    FutureProvider.autoDispose<List<PatientModel>>((ref) {
  final user = ref.watch(sessionProvider).valueOrNull;
  final page = ref.watch(patientPageProvider);
  if (user == null || !user.emailVerified) return const [];
  return ref.watch(patientsRepositoryProvider).listMyPatients(page: page);
});

final patientDetailProvider =
    FutureProvider.autoDispose.family<PatientModel, String>((ref, id) {
  final user = ref.watch(sessionProvider).valueOrNull;
  if (user == null) throw StateError('Inicia sesión');
  return ref.watch(patientsRepositoryProvider).getPatient(id);
});

/// Controlador del formulario "Añadir paciente".
class CreatePatientController extends AutoDisposeAsyncNotifier<PatientModel?> {
  @override
  FutureOr<PatientModel?> build() => null;

  Future<void> submit({
    required String fullName,
    required DateTime birthDate,
    SexType? sex,
    List<String> conditions = const [],
    String? notes,
  }) async {
    state = const AsyncLoading();
    final repo = ref.read(patientsRepositoryProvider);
    state = await AsyncValue.guard(() => repo.createPatient(
          fullName: fullName,
          birthDate: birthDate,
          sex: sex,
          conditions: conditions,
          notes: notes,
        ));
  }
}

final createPatientControllerProvider =
    AutoDisposeAsyncNotifierProvider<CreatePatientController, PatientModel?>(
        CreatePatientController.new);
