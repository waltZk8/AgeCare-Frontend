import '../../../core/utils/request_id.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../core/network/api_exception.dart';
import '../data/chat_repository.dart';

/// Vive solo durante la pantalla y la cuenta actual; nunca guarda chats en disco.
class ChatController extends ChangeNotifier {
  final ChatRepository repository;
  final String patientId;
  final VoidCallback onAccessLost;
  final _cancel = CancelToken();
  bool _disposed = false;
  List<ChatMessage> messages = const [];
  bool loading = false, sending = false, canSend = false, denied = false;
  bool loaded = false;
  int page = 1;
  String? error, sendError;
  String? _pendingText, _pendingId;
  bool get hasPendingSend => _pendingId != null;

  ChatController(
      {required this.repository,
      required this.patientId,
      required this.onAccessLost});

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  bool _accessError(Object e) {
    if (e is ApiException &&
        (e.statusCode == 401 || e.statusCode == 403 || e.statusCode == 404)) {
      denied = true;
      canSend = false;
      messages = const [];
      _pendingId = _pendingText = null;
      error =
          'Este círculo ya no está disponible para tu cuenta. Vuelve a tus círculos y actualiza.';
      _cancel.cancel('Acceso retirado');
      _emit();
      onAccessLost();
      return true;
    }
    return false;
  }

  Future<void> load({int? requestedPage}) async {
    if (_disposed || loading || sending || denied) return;
    final nextPage = requestedPage ?? page;
    if (nextPage < 1) return;
    if (nextPage != page) messages = const [];
    page = nextPage;
    loading = true;
    error = null;
    _emit();
    try {
      final result = await repository.load(patientId, page, _cancel);
      if (_disposed || denied) return;
      messages = List.unmodifiable(result.messages);
      canSend = result.canSend;
      loaded = true;
    } catch (e) {
      if (_disposed) return;
      if (!_accessError(e)) {
        canSend = false;
        error =
            'No pudimos actualizar el chat. El historial visible puede estar desactualizado. Reintenta antes de enviar.';
      }
    } finally {
      loading = false;
      _emit();
    }
  }

  Future<bool> send(String draft) async {
    if (_disposed || denied || sending || loading || !canSend) return false;
    final text = _pendingText ?? draft.trim();
    if (text.isEmpty || text.length > 2000) {
      sendError = 'Escribe un mensaje de entre 1 y 2000 caracteres.';
      _emit();
      return false;
    }
    _pendingText = text;
    _pendingId ??= newRequestId();
    sending = true;
    sendError = null;
    _emit();
    var confirmed = false;
    try {
      await repository.send(patientId, text, _pendingId!, _cancel);
      if (_disposed || denied) return false;
      _pendingText = _pendingId = null;
      confirmed = true;
    } catch (e) {
      if (_disposed) return false;
      if (!_accessError(e)) {
        // Un rechazo definitivo permite editar; una respuesta perdida conserva
        // el mismo identificador para no duplicar el mensaje en el reintento.
        if (e is ApiException &&
            e.statusCode >= 400 &&
            e.statusCode < 500 &&
            e.statusCode != 408) {
          _pendingText = _pendingId = null;
          sendError = e.message;
        } else {
          sendError =
              'No pudimos confirmar el envío. Puede haber llegado. Reintentar comprobará el mismo mensaje sin duplicarlo.';
        }
      }
    } finally {
      sending = false;
      _emit();
    }
    if (confirmed) await load(requestedPage: 1);
    return confirmed;
  }

  void discardRetry() {
    if (sending) return;
    _pendingText = _pendingId = null;
    sendError = null;
    _emit();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancel.cancel('Pantalla cerrada');
    super.dispose();
  }
}
