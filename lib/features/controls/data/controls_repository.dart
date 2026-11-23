import 'package:dio/dio.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

class CareControl {
  final String id, date, notes;
  final int version;
  CareControl.fromJson(Map<String, dynamic> json)
      : id = json['control_id'] as String,
        date = json['control_date'] as String,
        notes = json['notes'] as String,
        version = json['version'] as int;
}

class ControlsPage {
  final List<CareControl> items;
  final bool canEdit, hasMore;
  const ControlsPage(
      {required this.items, required this.canEdit, required this.hasMore});
}

abstract interface class ControlsRepository {
  Future<ControlsPage> load(String patient, int page, CancelToken cancel);
  Future<void> save(String patient, String date, String notes,
      CareControl? original, CancelToken cancel);
  Future<void> verifyMembership(String patient, CancelToken cancel);
}

class ApiControlsRepository implements ControlsRepository {
  final ApiClient api;
  ApiControlsRepository(this.api);
  @override
  Future<ControlsPage> load(String patient, int page, CancelToken cancel) =>
      guardApiCall(() async {
        final r = await api.dio.get<Map<String, dynamic>>(
            '/patients/$patient/controls',
            queryParameters: {'page': page},
            cancelToken: cancel);
        final json = r.data!;
        return ControlsPage(
            items: (json['items'] as List)
                .map((e) => CareControl.fromJson(e as Map<String, dynamic>))
                .toList(),
            canEdit: json['can_edit'] == true,
            hasMore: json['has_more'] == true);
      });
  @override
  Future<void> save(String patient, String date, String notes,
          CareControl? original, CancelToken cancel) =>
      guardApiCall(() async {
        final body = {
          'control_date': date,
          'notes': notes.trim(),
          if (original != null) 'version': original.version
        };
        final path = '/patients/$patient/controls';
        if (original == null) {
          await api.dio.post(path, data: body, cancelToken: cancel);
        } else {
          await api.dio
              .patch('$path/${original.id}', data: body, cancelToken: cancel);
        }
      });
  @override
  Future<void> verifyMembership(String patient, CancelToken cancel) =>
      guardApiCall(() async {
        await api.dio.get('/patients/$patient', cancelToken: cancel);
      });
}
