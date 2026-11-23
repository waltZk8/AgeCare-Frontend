import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/request_id.dart';
import '../data/routine_repository.dart';

class RoutineController extends ChangeNotifier {
  final RoutineRepository repository;
  final String patientId;
  final VoidCallback onAccessLost;
  final _cancel = CancelToken();
  bool _disposed = false;
  bool loading = false,
      saving = false,
      accessLost = false,
      restricted = false,
      stale = false,
      conflict = false;
  RoutineDay? day;
  int page = 1;
  String? error, feedback;
  ActivityInput? pendingCreate;
  String? _pendingId;
  bool get busy => loading || saving;
  bool get canEdit => !stale && !restricted && day?.canEdit == true;

  RoutineController(
      {required this.repository,
      required this.patientId,
      required this.onAccessLost});
  void _emit() {
    if (!_disposed) notifyListeners();
  }

  bool _isDenied(Object e) =>
      e is ApiException && [401, 403, 404].contains(e.statusCode);
  Future<bool> _checkAccess(Object e, {bool moduleRead = false}) async {
    if (!_isDenied(e)) return false;
    try {
      await repository.verifyMembership(patientId, _cancel);
      if (_disposed) return true;
      // Un rechazo de rutina no implica perder acceso a todo el círculo.
      if (moduleRead) {
        restricted = true;
        day = null;
        pendingCreate = null;
        _pendingId = null;
        error =
            'Tu permiso en este círculo no permite usar la agenda. Puedes volver a Ficha o Chat.';
      } else {
        stale = true;
        feedback =
            'La acción ya no está disponible. Cierra el formulario y actualiza la agenda antes de continuar.';
      }
    } catch (checkError) {
      if (_disposed) return true;
      day = null;
      if (_isDenied(checkError)) {
        pendingCreate = null;
        _pendingId = null;
        accessLost = true;
        _cancel.cancel('Acceso retirado');
        onAccessLost();
      } else {
        stale = true;
        error =
            'No pudimos volver a comprobar el acceso. Reintenta cuando tengas conexión.';
      }
    }
    return true;
  }

  Future<void> load(
      {String? date, int requestedPage = 1, bool today = false}) async {
    if (_disposed || busy || accessLost) return;
    final target = today ? null : date ?? day?.date;
    if (target != day?.date || requestedPage != page) day = null;
    page = requestedPage;
    loading = true;
    error = null;
    restricted = false;
    _emit();
    try {
      final result = await repository.load(patientId, target, page, _cancel);
      if (_disposed || accessLost) return;
      day = result;
      stale = false;
    } catch (e) {
      if (_disposed) return;
      stale = true;
      if (!await _checkAccess(e, moduleRead: true)) {
        error =
            'No pudimos actualizar la agenda. Reintenta antes de modificar actividades.';
      }
    } finally {
      loading = false;
      _emit();
    }
  }

  Future<void> recheckWhileEditing() =>
      load(date: day?.date, requestedPage: page);

  Future<bool> save(ActivityInput input, {RoutineActivity? original}) async {
    if (_disposed || busy || accessLost || !canEdit || conflict) return false;
    final chosen = pendingCreate ?? input;
    if (chosen.title.trim().length < 2 ||
        chosen.title.trim().length > 120 ||
        chosen.notes.trim().length > 1200) {
      feedback = 'Revisa el título y las notas de la actividad.';
      _emit();
      return false;
    }
    if (original == null) {
      pendingCreate ??= input;
      _pendingId ??= newRequestId();
    }
    saving = true;
    feedback = null;
    _emit();
    RoutineActivity? result;
    try {
      result = original == null
          ? await repository.create(patientId, chosen, _pendingId!, _cancel)
          : await repository.edit(patientId, original, chosen, _cancel);
      if (_disposed || accessLost) return false;
      pendingCreate = null;
      _pendingId = null;
      feedback =
          original == null ? 'Actividad creada.' : 'Actividad actualizada.';
    } catch (e) {
      if (_disposed) return false;
      if (!await _checkAccess(e)) {
        if (e is ApiException &&
            e.statusCode >= 400 &&
            e.statusCode < 500 &&
            e.statusCode != 408) {
          pendingCreate = null;
          _pendingId = null;
          conflict = e.statusCode == 409;
          feedback = e.message;
        } else {
          feedback = original == null
              ? 'No pudimos confirmar la creación. Puede haberse guardado. Reintenta el mismo envío para evitar duplicados.'
              : 'No pudimos confirmar el cambio. Conservamos lo que escribiste; actualiza antes de volver a editar.';
          if (original != null) conflict = true;
        }
      }
    } finally {
      saving = false;
      _emit();
    }
    if (result != null) {
      await load(date: result.date);
      return true;
    }
    return false;
  }

  Future<void> setStatus(RoutineActivity activity, bool done) async {
    if (_disposed || busy || stale || accessLost || !activity.canChangeStatus) {
      return;
    }
    saving = true;
    feedback = null;
    _emit();
    try {
      await repository.changeStatus(patientId, activity, done, _cancel);
      if (!_disposed) {
        feedback = done
            ? 'Actividad marcada como realizada.'
            : 'Actividad devuelta a pendiente.';
      }
    } catch (e) {
      if (_disposed) return;
      if (!await _checkAccess(e)) {
        feedback = e is ApiException && e.statusCode == 409
            ? 'La actividad cambió en otra pantalla. Actualizamos la agenda; revisa su estado antes de continuar.'
            : 'No pudimos confirmar el cambio. Revisa el estado actualizado antes de repetirlo.';
      }
    } finally {
      saving = false;
      _emit();
    }
    if (!_disposed && !accessLost && !restricted) {
      await load(date: day?.date, requestedPage: page);
    }
  }

  void closeForm() {
    pendingCreate = null;
    _pendingId = null;
    conflict = false;
    feedback = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _cancel.cancel('Pantalla cerrada');
    super.dispose();
  }
}
