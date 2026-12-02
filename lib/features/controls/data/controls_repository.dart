import 'package:dio/dio.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

class CareControl {
  final String id, date, notes;
  final String kind;
  final String? authorName, authorId, editedBy, editedAt;
  final bool? canEdit, canDelete;
  final int version;
  CareControl.fromJson(Map<String, dynamic> json)
      : id = json['control_id'] as String,
        date = json['control_date'] as String,
        notes = json['notes'] as String,
        version = json['version'] as int,
        kind = json['kind'] as String? ?? 'control',
        authorName = json['author_name'] as String?,
        authorId = json['author_id'] as String?,
        editedBy = json['edited_by'] as String?,
        editedAt = json['edited_at'] as String?,
        canEdit = json['can_edit'] as bool?,
        canDelete = json['can_delete'] as bool?;
}

const controlKinds = {
  'control': 'Control',
  'exam': 'Examen',
  'instruction': 'Indicación',
  'note': 'Nota'
};

class ControlsPage {
  final List<CareControl> items;
  final bool canEdit, hasMore, clinicalLog;
  const ControlsPage(
      {required this.items,
      required this.canEdit,
      required this.hasMore,
      this.clinicalLog = false});
}

abstract interface class ControlsRepository {
  Future<ControlsPage> load(String patient, int page, CancelToken cancel,
      {String? kind});
  Future<void> save(String patient, String date, String notes,
      CareControl? original, CancelToken cancel,
      {String kind = 'control', bool clinicalLog = false});
  Future<void> delete(String patient, CareControl row, CancelToken cancel);
  Future<void> verifyMembership(String patient, CancelToken cancel);
}

class ApiControlsRepository implements ControlsRepository {
  final ApiClient api;
  ApiControlsRepository(this.api);
  @override
  Future<ControlsPage> load(String patient, int page, CancelToken cancel,
          {String? kind}) =>
      guardApiCall(() async {
        final r = await api.dio.get<Map<String, dynamic>>(
            '/patients/$patient/controls',
            queryParameters: {
              'page': page,
              'journal': true,
              if (kind != null) 'kind': kind
            },
            cancelToken: cancel);
        final json = r.data!;
        return ControlsPage(
            items: (json['items'] as List)
                .map((e) => CareControl.fromJson(e as Map<String, dynamic>))
                .toList(),
            canEdit: json['can_edit'] == true,
            hasMore: json['has_more'] == true,
            clinicalLog: json['clinical_log'] == true);
      });
  @override
  Future<void> save(String patient, String date, String notes,
          CareControl? original, CancelToken cancel,
          {String kind = 'control', bool clinicalLog = false}) =>
      guardApiCall(() async {
        final body = {
          'control_date': date,
          'notes': notes.trim(),
          if (clinicalLog) 'kind': kind,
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
  Future<void> delete(String patient, CareControl row, CancelToken cancel) =>
      guardApiCall(() async {
        await api.dio.delete('/patients/$patient/controls/${row.id}',
            queryParameters: {'version': row.version}, cancelToken: cancel);
      });
  @override
  Future<void> verifyMembership(String patient, CancelToken cancel) =>
      guardApiCall(() async {
        await api.dio.get('/patients/$patient', cancelToken: cancel);
      });
}
