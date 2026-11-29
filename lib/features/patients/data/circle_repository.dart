import 'package:dio/dio.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/domain/enums.dart';

class CircleRepository {
  final ApiClient api;
  CircleRepository(this.api);

  static String parseInvitation(String input) {
    final code = input.trim();
    if (RegExp(r'^[A-Za-z0-9_-]{32,128}$').hasMatch(code)) return code;

    final digits = code.replaceAll(RegExp(r'[\s-]'), '');
    if (RegExp(r'^[0-9]{12}$').hasMatch(digits)) return digits;

    throw const FormatException(
        'Pega el código de invitación completo que recibiste.');
  }

  Future<Map<String, dynamic>> preview(String token) => guardApiCall(() async {
        final response =
            await api.dio.post('/invitations/preview', data: {'token': token});
        return response.data as Map<String, dynamic>;
      });

  Future<void> accept(String token, String patientId) => guardApiCall(() async {
        await api.dio.post('/invitations/accept',
            data: {'token': token, 'expected_patient_id': patientId});
      });

  Future<Map<String, dynamic>> invite(
          String patientId, String email, RoleType role) =>
      guardApiCall(() async {
        final response = await api.dio.post('/patients/$patientId/invitations',
            data: {'email': email.trim(), 'role': role.apiValue},
            options: Options(headers: {'X-AgeCare-Client': 'mobile'}));
        return response.data as Map<String, dynamic>;
      });
}
