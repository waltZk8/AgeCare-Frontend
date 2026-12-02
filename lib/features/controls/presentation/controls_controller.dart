import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../core/network/api_exception.dart';
import '../data/controls_repository.dart';

class ControlsController extends ChangeNotifier {
  final ControlsRepository repository;
  final String patientId;
  final VoidCallback onAccessLost;
  final cancel = CancelToken();
  bool _disposed = false;
  bool loading = false,
      saving = false,
      stale = false,
      accessLost = false,
      reviewRequired = false;
  ControlsPage? data;
  int page = 1;
  String? kind;
  String? error, feedback;
  bool get busy => loading || saving;
  bool get canEdit => !stale && !accessLost && data?.canEdit == true;
  ControlsController(
      {required this.repository,
      required this.patientId,
      required this.onAccessLost});
  void _emit() {
    if (!_disposed) notifyListeners();
  }

  bool _denied(Object e) =>
      e is ApiException && [401, 403, 404].contains(e.statusCode);

  Future<void> _failure(Object e) async {
    if (_disposed) return;
    if (_denied(e)) {
      // Un control eliminado o un permiso de escritura retirado no equivale
      // necesariamente a perder la membresía del círculo.
      stale = true;
      try {
        await repository.verifyMembership(patientId, cancel);
        if (_disposed) return;
        feedback =
            'La acción ya no está disponible. Vuelve al listado y actualiza los permisos.';
      } catch (check) {
        if (_disposed) return;
        data = null;
        if (_denied(check)) {
          accessLost = true;
          cancel.cancel('Acceso retirado');
          onAccessLost();
        } else {
          error =
              'No pudimos comprobar el acceso. Revisa tu conexión y actualiza.';
        }
      }
    } else {
      feedback = e is ApiException && e.statusCode >= 400 && e.statusCode < 500
          ? e.message
          : 'No pudimos confirmar el guardado. Puede haberse realizado. Vuelve al listado y revísalo antes de crear o editar nuevamente.';
    }
  }

  Future<void> load({int requestedPage = 1}) async {
    if (_disposed || busy || accessLost) return;
    loading = true;
    error = null;
    // No conservar otra página ni datos sensibles al fallar una actualización.
    data = null;
    page = requestedPage;
    _emit();
    try {
      final result = await repository.load(patientId, page, cancel, kind: kind);
      if (_disposed || accessLost) return;
      data = result;
      stale = false;
    } catch (e) {
      if (_disposed) return;
      stale = true;
      await _failure(e);
      if (!accessLost) {
        error ??=
            'No pudimos cargar los controles. Reintenta cuando tengas conexión.';
      }
    } finally {
      loading = false;
      _emit();
    }
  }

  Future<bool> save(String date, String notes,
      {CareControl? original, String kind = 'control'}) async {
    if (_disposed || busy || !canEdit || reviewRequired) return false;
    if (original?.canEdit == false) return false;
    final parsed = DateTime.tryParse(date);
    if (parsed == null ||
        parsed.toIso8601String().substring(0, 10) != date ||
        notes.trim().isEmpty ||
        notes.trim().runes.length > 1200) {
      feedback =
          'Selecciona una fecha válida y escribe notas de hasta 1200 caracteres.';
      _emit();
      return false;
    }
    saving = true;
    feedback = null;
    _emit();
    bool saved = false;
    try {
      await repository.save(patientId, date, notes.trim(), original, cancel,
          kind: kind, clinicalLog: data?.clinicalLog == true);
      if (_disposed || accessLost) return false;
      saved = true;
      feedback =
          original == null ? 'Control registrado.' : 'Control actualizado.';
    } catch (e) {
      if (_disposed) return false;
      // La API no acepta clave de idempotencia. Nunca repetir automáticamente
      // una creación incierta, ni sobrescribir una versión en conflicto.
      reviewRequired =
          !(e is ApiException && [400, 422, 429].contains(e.statusCode));
      await _failure(e);
    } finally {
      saving = false;
      _emit();
    }
    if (saved) await load();
    return saved;
  }

  void closeForm() {
    reviewRequired = false;
    feedback = null;
  }

  Future<void> filter(String? selected) async {
    if (busy) return;
    kind = selected;
    await load();
  }

  Future<bool> delete(CareControl row) async {
    if (_disposed || busy || row.canDelete != true) return false;
    saving = true;
    _emit();
    var done = false;
    try {
      await repository.delete(patientId, row, cancel);
      done = true;
    } catch (e) {
      await _failure(e);
    } finally {
      saving = false;
      _emit();
    }
    if (done) await load();
    return done;
  }

  @override
  void dispose() {
    _disposed = true;
    cancel.cancel('Pantalla cerrada');
    super.dispose();
  }
}
