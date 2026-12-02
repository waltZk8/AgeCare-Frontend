import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/network/api_exception.dart';
import '../../core/providers/core_providers.dart';
import '../../core/utils/request_id.dart';

abstract interface class MarketRepository {
  Future<Map<String, dynamic>> read(
      String path, Map<String, dynamic> query, CancelToken cancel);
  Future<Map<String, dynamic>> write(String method, String path,
      Map<String, dynamic> data, CancelToken cancel);
}

class ApiMarketRepository implements MarketRepository {
  final Ref ref;
  ApiMarketRepository(this.ref);
  @override
  Future<Map<String, dynamic>> read(
          String path, Map<String, dynamic> query, CancelToken cancel) =>
      guardApiCall(() async => (await ref
              .read(apiClientProvider)
              .dio
              .get<Map<String, dynamic>>('/marketplace$path',
                  queryParameters: query, cancelToken: cancel))
          .data!);
  @override
  Future<Map<String, dynamic>> write(String method, String path,
          Map<String, dynamic> data, CancelToken cancel) =>
      guardApiCall(() async {
        final response = await ref
            .read(apiClientProvider)
            .dio
            .request<Map<String, dynamic>>('/marketplace$path',
                data: data,
                cancelToken: cancel,
                options: Options(method: method));
        if (method == 'DELETE') return response.data ?? <String, dynamic>{};
        return response.data!;
      });
}

final marketRepositoryProvider =
    Provider<MarketRepository>((ref) => ApiMarketRepository(ref));

enum MarketView { catalog, profile, inbox, conversation, compose }

class PendingMarketMessage {
  final String path;
  final Map<String, dynamic> payload;
  PendingMarketMessage(this.path, Map<String, dynamic> data)
      : payload = Map.unmodifiable(data);
}

class MarketController extends ChangeNotifier {
  final MarketRepository repository;
  final bool caregiver;
  MarketController(this.repository, {required this.caregiver}) {
    view = caregiver ? MarketView.profile : MarketView.catalog;
  }
  late MarketView view;
  Map<String, dynamic>? data;
  String? inquiryId, caregiverId, error, feedback;
  String query = '';
  int page = 1, _epoch = 0;
  bool loading = false,
      saving = false,
      stale = false,
      denied = false,
      _disposed = false;
  CancelToken? _readCancel;
  final _writeCancel = CancelToken();
  PendingMarketMessage? pending;
  bool get busy => loading || saving;
  bool get closed => ['accepted', 'discarded'].contains(data?['status']);
  List<Map<String, dynamic>> get items => (data?['items'] as List? ?? [])
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();
  void _emit() {
    if (!_disposed) notifyListeners();
  }

  String _message(Object e) => e is ApiException
      ? e.message
      : 'No pudimos actualizar la información. Revisa tu conexión.';
  void _failure(Object e) {
    error = _message(e);
    if (e is ApiException && [401, 403, 404].contains(e.statusCode)) {
      denied = true;
      data = null;
      pending = null;
      caregiverId = null;
      inquiryId = null;
    }
  }

  Future<void> load(
      {MarketView? target, int? requestedPage, String? search}) async {
    if (_disposed || saving) return;
    final next = target ?? view;
    if ((next == MarketView.catalog && caregiver) ||
        (next == MarketView.profile && !caregiver)) {
      return;
    }
    if (pending != null && next != view) return;
    final keepData = [MarketView.catalog, MarketView.profile].contains(next) &&
        next == view &&
        (requestedPage ?? 1) == page &&
        (search ?? query) == query;
    view = next;
    page = requestedPage ?? 1;
    query = search ?? query;
    final epoch = ++_epoch;
    _readCancel?.cancel();
    final cancel = _readCancel = CancelToken();
    loading = true;
    if (!keepData) {
      data = null;
    }
    error = null;
    feedback = null;
    denied = false;
    _emit();
    try {
      final path = switch (view) {
        MarketView.catalog => '/caregivers',
        MarketView.profile => '/profile',
        MarketView.inbox => '/inquiries',
        MarketView.conversation => '/inquiries/$inquiryId/messages',
        MarketView.compose => throw StateError('Compose has no feed'),
      };
      final result = await repository.read(path,
          {'page': page, if (view == MarketView.catalog) 'q': query}, cancel);
      if (_disposed || epoch != _epoch) return;
      data = result;
      stale = false;
    } catch (e) {
      if (!_disposed && epoch == _epoch) {
        stale = true;
        _failure(e);
      }
    } finally {
      if (!_disposed && epoch == _epoch) {
        loading = false;
        _emit();
      }
    }
  }

  Future<void> openInquiry(String id) async {
    if (busy || pending != null) return;
    inquiryId = id;
    await load(target: MarketView.conversation);
  }

  void compose(String id) {
    if (busy || pending != null || caregiver) return;
    ++_epoch;
    _readCancel?.cancel();
    caregiverId = id;
    inquiryId = null;
    data = null;
    error = null;
    feedback = null;
    stale = false;
    view = MarketView.compose;
    _emit();
  }

  void discardPending() {
    if (!busy) {
      pending = null;
      _emit();
    }
  }

  Future<bool> send(String text) async {
    if (_disposed ||
        busy ||
        denied ||
        stale ||
        closed ||
        ![MarketView.conversation, MarketView.compose].contains(view)) {
      return false;
    }
    final content = text.trim();
    if (pending == null && (content.isEmpty || content.length > 2000)) {
      error = 'Escribe un mensaje de hasta 2000 caracteres.';
      _emit();
      return false;
    }
    pending ??= PendingMarketMessage(
        view == MarketView.compose
            ? '/inquiries'
            : '/inquiries/$inquiryId/messages',
        {
          'text': content,
          'client_id': newRequestId(),
          if (view == MarketView.compose) 'caregiver_id': caregiverId
        });
    saving = true;
    error = null;
    _emit();
    bool sent = false;
    try {
      final result = await repository.write(
          'POST', pending!.path, pending!.payload, _writeCancel);
      if (_disposed) return false;
      inquiryId = result['inquiry_id'] as String? ?? inquiryId;
      pending = null;
      sent = true;
    } catch (e) {
      if (_disposed) return false;
      _failure(e);
      if (e is ApiException &&
          e.statusCode >= 400 &&
          e.statusCode < 500 &&
          e.statusCode != 408) {
        pending = null;
        stale = true;
      } else {
        error =
            'No pudimos confirmar el envío. El reintento conservará el mismo mensaje para evitar duplicados.';
      }
    } finally {
      saving = false;
      _emit();
    }
    if (sent && inquiryId != null) {
      await load(target: MarketView.conversation);
    }
    return sent;
  }

  Future<bool> saveProfile(Map<String, dynamic> input) async {
    if (_disposed ||
        busy ||
        !caregiver ||
        view != MarketView.profile ||
        stale ||
        denied) {
      return false;
    }
    return _update('PUT', '/profile', input);
  }

  Future<bool> changeState(String status) async {
    if (_disposed ||
        busy ||
        stale ||
        denied ||
        pending != null ||
        view != MarketView.conversation ||
        data == null) {
      return false;
    }
    if (status == 'accepted' && data!['can_accept'] != true ||
        status == 'pending' && data!['can_reopen'] != true ||
        !['accepted', 'pending', 'discarded'].contains(status)) {
      return false;
    }
    return _update('PATCH', '/inquiries/$inquiryId',
        {'status': status, 'version': data!['version']});
  }

  Future<bool> _update(
      String method, String path, Map<String, dynamic> input) async {
    saving = true;
    error = null;
    _emit();
    bool success = false;
    try {
      await repository.write(method, path, input, _writeCancel);
      if (_disposed) return false;
      success = true;
    } catch (e) {
      if (_disposed) return false;
      _failure(e);
      stale = true;
      // A lost PUT/PATCH response may already be committed. Force a read;
      // never repeat automatically with an old version.
    } finally {
      saving = false;
      _emit();
    }
    if (success) {
      await load();
      feedback = 'Cambios guardados.';
      _emit();
    }
    return success;
  }

  @override
  void dispose() {
    _disposed = true;
    ++_epoch;
    _readCancel?.cancel();
    _writeCancel.cancel();
    data = null;
    pending = null;
    super.dispose();
  }
}
