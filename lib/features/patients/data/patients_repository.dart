import '../../../core/domain/enums.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../domain/patient_model.dart';

/// Creación, consulta y listado paginado de fichas autorizadas por la API.
class PatientsRepository {
  final ApiClient _apiClient;

  PatientsRepository({required ApiClient apiClient}) : _apiClient = apiClient;

  /// POST /patients. El 201 confirma la creación sin depender de otro GET.
  Future<PatientModel> createPatient({
    required String fullName,
    DateTime? birthDate,
    SexType? sex,
    String? photoUrl,
    List<String> conditions = const [],
    String? notes,
  }) {
    return guardApiCall(() async {
      final createResponse = await _apiClient.dio.post('/patients', data: {
        'full_name': fullName,
        if (birthDate != null) 'birth_date': _formatDate(birthDate),
        if (sex != null) 'sex': sex.apiValue,
        if (photoUrl != null) 'photo_url': photoUrl,
        'conditions': conditions,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
      });

      final patientId =
          (createResponse.data as Map<String, dynamic>)['patient_id'] as String;
      // El 201 ya creó la ficha. No convertir un fallo del GET posterior
      // en una falsa creación fallida que invite a duplicarla.
      return PatientModel(
          id: patientId,
          fullName: (createResponse.data as Map<String, dynamic>)['full_name']
              as String,
          birthDate: birthDate,
          sex: sex,
          photoUrl: photoUrl,
          conditions: conditions,
          notes: notes,
          role: RoleType.family,
          isOwner: true);
    });
  }

  /// `GET /api/v1/patients/{patient_id}` (4.3). 403 si el usuario no
  /// pertenece al círculo de cuidado del paciente; 404 si no existe.
  Future<PatientModel> getPatient(String patientId) {
    return guardApiCall(() async {
      final response = await _apiClient.dio.get('/patients/$patientId');
      return PatientModel.fromJson(response.data as Map<String, dynamic>);
    });
  }

  /// Lista solo fichas autorizadas, en páginas de veinte resultados.
  Future<List<PatientModel>> listMyPatients({int page = 1}) {
    return guardApiCall(() async {
      final response = await _apiClient.dio
          .get('/patients', queryParameters: {'page': page, 'page_size': 20});
      final items =
          (response.data as Map<String, dynamic>)['items'] as List<dynamic>;
      return items
          .map((e) => PatientModel.fromJson(e as Map<String, dynamic>))
          .toList();
    });
  }

  Future<void> archive(String patientId, int version) => guardApiCall(() async {
        await _apiClient.dio.post<void>('/patients/$patientId/archive',
            data: {'version': version});
      });

  String _formatDate(DateTime date) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${date.year}-${two(date.month)}-${two(date.day)}';
  }
}
