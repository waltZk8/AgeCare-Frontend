import 'package:dio/dio.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/domain/enums.dart';

class CircleRepository {
  final ApiClient api;
  CircleRepository(this.api);

  static String parseInvitation(String input) {
    var token = input.trim();
    final url = Uri.tryParse(token);
    if (url != null && url.hasScheme) {
      if (url.scheme != 'https' ||
          url.host != 'agecarevercelmvp.vercel.app' ||
          url.userInfo.isNotEmpty ||
          url.path != '/conectado/') {
        // La web también comparte /conectado sin barra final.
        if (url.scheme != 'https' ||
            url.host != 'agecarevercelmvp.vercel.app' ||
            url.userInfo.isNotEmpty ||
            url.path != '/conectado') {
          throw const FormatException(
              'Pega un enlace de invitación de AgeCare o su código.');
        }
      }
      token = Uri.splitQueryString(url.fragment)['invitacion'] ?? '';
    }
    if (RegExp(r'^[0-9\s-]+$').hasMatch(token)) {
      token = token.replaceAll(RegExp(r'[\s-]'), '');
    }
    if (!RegExp(r'^[0-9]{12}$|^[A-Za-z0-9_-]{32,128}$').hasMatch(token)) {
      throw const FormatException(
          'El código de invitación no tiene un formato válido.');
    }
    return token;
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
