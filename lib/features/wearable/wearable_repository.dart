import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/network/api_exception.dart';
import '../../core/providers/core_providers.dart';

enum LinkState { notLinked, pending, active, revoked }

class SpikeCredentials {
  final int applicationId;
  final String endUserId;
  final String signature;
  const SpikeCredentials(this.applicationId, this.endUserId, this.signature);
}

class WearableStatus {
  final LinkState state;
  final bool consent;
  const WearableStatus(this.state, this.consent);
}

abstract interface class WearableRepository {
  Future<WearableStatus> status();
  Future<String> grant();
  Future<void> revoke();
  Future<void> link();
  Future<SpikeCredentials> connection();
}

final wearableRepositoryProvider =
    Provider.autoDispose.family<WearableRepository, String>((ref, id) {
  final cancel = CancelToken();
  ref.onDispose(cancel.cancel);
  return ApiWearableRepository(ref.watch(apiClientProvider).dio, id, cancel);
});

class ApiWearableRepository implements WearableRepository {
  final Dio dio;
  final String id;
  final CancelToken cancel;
  ApiWearableRepository(this.dio, this.id, this.cancel);
  String get path => '/patients/${Uri.encodeComponent(id)}/wearable';

  @override
  Future<WearableStatus> status() => guardApiCall(() async {
        final data = (await dio.get<Map<String, dynamic>>('$path/status',
                cancelToken: cancel))
            .data!;
        final state = switch (data['status']) {
          'not_linked' => LinkState.notLinked,
          'active' => LinkState.active,
          'pending' => LinkState.pending,
          'revoked' => LinkState.revoked,
          _ => throw const FormatException(),
        };
        return WearableStatus(state, data['consent_granted'] as bool);
      });
  @override
  Future<String> grant() => _postValue('consent', 'policy_version');
  @override
  Future<SpikeCredentials> connection() => guardApiCall(() async {
        final data = (await dio.post<Map<String, dynamic>>(
                '$path/spike-connection',
                cancelToken: cancel))
            .data;
        if (data
            case {
              'application_id': int app,
              'end_user_id': String id,
              'signature': String signature
            }
            when app > 0 &&
                id.isNotEmpty &&
                RegExp(r'^[0-9a-f]{64}$').hasMatch(signature)) {
          return SpikeCredentials(app, id, signature);
        }
        throw const FormatException();
      });
  Future<String> _postValue(String route, String field) =>
      guardApiCall(() async {
        final data = (await dio.post<Map<String, dynamic>>('$path/$route',
                cancelToken: cancel))
            .data;
        final value = data?[field];
        if (value is! String || value.trim().isEmpty) {
          throw const FormatException();
        }
        return value;
      });
  @override
  Future<void> revoke() => guardApiCall(() async {
        await dio.delete('$path/consent', cancelToken: cancel);
      });
  @override
  Future<void> link() => guardApiCall(() async {
        await dio.post(path, cancelToken: cancel);
      });
}
