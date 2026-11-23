import 'package:dio/dio.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

class ActivityInput {
  final String title, notes, date, time;
  const ActivityInput(
      {required this.title,
      required this.notes,
      required this.date,
      required this.time});
  Map<String, dynamic> toJson() => {
        'title': title.trim(),
        'notes': notes.trim(),
        'activity_date': date,
        'activity_time': time
      };
}

class RoutineActivity {
  final String id, title, notes, date, time, status;
  final int version;
  final bool canEdit, canChangeStatus;
  bool get done => status == 'done';
  RoutineActivity.fromJson(Map<String, dynamic> j)
      : id = j['activity_id'] as String,
        title = j['title'] as String,
        notes = j['notes'] as String,
        date = j['activity_date'] as String,
        time = j['activity_time'] as String,
        status = j['status'] as String,
        version = j['version'] as int,
        canEdit = j['can_edit'] == true,
        canChangeStatus = j['can_change_status'] == true;
}

class RoutineDay {
  final List<RoutineActivity> activities;
  final String date;
  final bool canEdit, hasMore;
  const RoutineDay(
      {required this.activities,
      required this.date,
      required this.canEdit,
      required this.hasMore});
}

abstract interface class RoutineRepository {
  Future<RoutineDay> load(
      String patient, String? day, int page, CancelToken cancel);
  Future<RoutineActivity> create(
      String patient, ActivityInput input, String clientId, CancelToken cancel);
  Future<RoutineActivity> edit(String patient, RoutineActivity original,
      ActivityInput input, CancelToken cancel);
  Future<RoutineActivity> changeStatus(
      String patient, RoutineActivity original, bool done, CancelToken cancel);
  Future<void> verifyMembership(String patient, CancelToken cancel);
}

class ApiRoutineRepository implements RoutineRepository {
  final ApiClient api;
  ApiRoutineRepository(this.api);
  String _path(String id) => '/patients/$id/activities';
  @override
  Future<RoutineDay> load(
          String patient, String? day, int page, CancelToken cancel) =>
      guardApiCall(() async {
        final r = await api.dio.get<Map<String, dynamic>>(_path(patient),
            queryParameters: {if (day != null) 'on': day, 'page': page},
            cancelToken: cancel);
        final j = r.data!;
        if (j['timezone'] != 'America/Santiago') {
          throw const FormatException('Zona horaria no compatible.');
        }
        return RoutineDay(
            activities: (j['items'] as List)
                .map((a) => RoutineActivity.fromJson(a as Map<String, dynamic>))
                .toList(),
            date: j['date'] as String,
            canEdit: j['can_edit'] == true,
            hasMore: j['has_more'] == true);
      });
  @override
  Future<RoutineActivity> create(String patient, ActivityInput input,
          String clientId, CancelToken cancel) =>
      guardApiCall(() async {
        final r = await api.dio.post<Map<String, dynamic>>(_path(patient),
            data: {...input.toJson(), 'client_id': clientId},
            cancelToken: cancel);
        return RoutineActivity.fromJson(r.data!);
      });
  @override
  Future<RoutineActivity> edit(String patient, RoutineActivity original,
          ActivityInput input, CancelToken cancel) =>
      guardApiCall(() async {
        final r = await api.dio.patch<Map<String, dynamic>>(
            '${_path(patient)}/${original.id}',
            data: {...input.toJson(), 'version': original.version},
            cancelToken: cancel);
        return RoutineActivity.fromJson(r.data!);
      });
  @override
  Future<RoutineActivity> changeStatus(String patient, RoutineActivity original,
          bool done, CancelToken cancel) =>
      guardApiCall(() async {
        final r = await api.dio.patch<Map<String, dynamic>>(
            '${_path(patient)}/${original.id}/status',
            data: {
              'status': done ? 'done' : 'pending',
              'version': original.version
            },
            cancelToken: cancel);
        return RoutineActivity.fromJson(r.data!);
      });
  @override
  Future<void> verifyMembership(String patient, CancelToken cancel) =>
      guardApiCall(() async {
        await api.dio.get('/patients/$patient', cancelToken: cancel);
      });
}
