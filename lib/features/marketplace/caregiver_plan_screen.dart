import '../console/console_catalog.dart';
import '../support/support_screen.dart';
import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/core_providers.dart';
import '../../core/domain/enums.dart';
import '../auth/presentation/providers/session_provider.dart';
import 'plan_comparison.dart';

final planRequestProvider = Provider<
    Future<Map<String, dynamic>> Function(
        String, String, Map<String, dynamic>?, CancelToken)>((ref) =>
    (method, path, data, c) async => (await ref
            .read(apiClientProvider)
            .dio
            .request<Map<String, dynamic>>('/caregiver-plan$path',
                data: data, cancelToken: c, options: Options(method: method)))
        .data!);

class CaregiverPlanScreen extends ConsumerStatefulWidget {
  const CaregiverPlanScreen({super.key});
  @override
  ConsumerState<CaregiverPlanScreen> createState() => _PlanState();
}

class _PlanState extends ConsumerState<CaregiverPlanScreen> {
  final _cancel = CancelToken();
  Map<String, dynamic>? _plan, _data;
  String? _error, _view;
  bool _busy = false;
  int _page = 1;
  late final _owner = ref.read(sessionProvider).valueOrNull?.id;
  bool get _permitted {
    final u = ref.read(sessionProvider).valueOrNull;
    return u?.id == _owner && u?.profile == RoleType.caregiver;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _permitted) unawaited(_read(''));
    });
  }

  Future<void> _read(String path, {int page = 1}) async {
    if (_busy || !_permitted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await ref.read(planRequestProvider)(
          'GET', page == 1 ? path : '$path?page=$page', null, _cancel);
      if (mounted && _permitted) {
        setState(() {
          if (path == '') {
            _plan = data;
            if (data['plan'] != 'premium') {
              _data = null;
              _view = null;
            }
          } else {
            _data = data;
            _view = path;
            _page = page;
          }
        });
      }
    } catch (e) {
      if (mounted && _permitted) {
        setState(() {
          if (e is DioException &&
              [401, 402, 403, 404].contains(e.response?.statusCode)) {
            _data = null;
            _plan = null;
            _view = null;
          }
          _error = e is DioException && e.response?.statusCode == 402
              ? 'Disponible con el plan Pro. Sin cobro desde la app.'
              : 'No pudimos consultar el plan. Conservamos la información anterior; reintenta.';
        });
        if (mounted &&
            _permitted &&
            e is DioException &&
            e.response?.statusCode == 402) {
          _premiumNotice();
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _open(String feature, String path) {
    if (_plan?['features']?[feature] != true) {
      setState(() => _error = null);
      _premiumNotice();
      return;
    }
    unawaited(_read(path));
  }

  void _premiumNotice() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
          showCloseIcon: true,
          content:
              Text('Disponible con el plan Pro. Sin cobro desde la app.')));
  }

  Future<void> _featured() async {
    if (_plan?['features']?['featured_profile'] != true) {
      _open('featured_profile', '');
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(planRequestProvider)(
          'PUT', '/featured', {'enabled': _plan?['featured'] != true}, _cancel);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'No pudimos confirmar el cambio. Actualiza el plan antes de reintentar.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted) await _read('');
  }

  @override
  void dispose() {
    _cancel.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(sessionProvider);
    return Scaffold(
        appBar: AppBar(title: const Text('Mi plan de cuidadora')),
        body: !_permitted
            ? const Center(child: Text('Disponible para Cuidador.'))
            : ListView(padding: const EdgeInsets.all(20), children: [
                const Text(
                    'Check-in, tareas, registros, medicamentos, chat y SOS siguen siendo gratuitos.'),
                if (_plan != null)
                  Text(_plan!['plan'] == 'premium' ? 'Plan Pro' : 'Plan Gratis',
                      style: Theme.of(context).textTheme.headlineSmall),
                Text('${formatClp(proMonthlyClp)} al mes o '
                    '${formatClp(proYearlyClp)} al año.'),
                const Text('Sin cobros ni activación de pago en la app.'),
                if (_busy) const LinearProgressIndicator(),
                if (_error != null) Text(_error!),
                OutlinedButton(
                    onPressed: _busy ? null : () => _read(''),
                    child: const Text('Actualizar plan')),
                const Text(
                    'Fotos al grupo familiar: disponible con el plan Pro; se envían desde Chat o Recuerdos.'),
                OutlinedButton(
                    onPressed:
                        _busy ? null : () => _open('job_offers', '/offers'),
                    child: const Text('Ofertas de trabajo')),
                OutlinedButton(
                    onPressed: _busy ? null : _featured,
                    child: Text(_plan?['featured'] == true
                        ? 'Dejar de destacar perfil'
                        : 'Destacar perfil profesional')),
                OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _open('extended_reports', '/history'),
                    child: const Text('Historial extendido')),
                OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _open('extended_reports', '/report'),
                    child: const Text('Reporte extendido')),
                if (_data?['csv'] != null) ...[
                  SelectableText(_data!['csv'] as String),
                  TextButton(
                      onPressed: () => Clipboard.setData(
                          ClipboardData(text: _data!['csv'] as String)),
                      child: const Text('Copiar reporte CSV'))
                ],
                for (final raw in _data?['items'] as List<dynamic>? ?? [])
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${raw['title'] ?? raw['date'] ?? ''}'),
                                Text(
                                    '${raw['description'] ?? raw['text'] ?? ''}'),
                                if (raw['contact'] != null)
                                  SelectableText(
                                      'Contacto fuera de la app: ${raw['contact']}')
                              ]))),
                if (_data != null &&
                    _data?['items'] is List &&
                    (_data!['items'] as List).isEmpty)
                  const Text('No hay registros disponibles.'),
                if (_view != null && _data?['items'] is List)
                  Wrap(children: [
                    if (_page > 1)
                      TextButton(
                          onPressed: _busy
                              ? null
                              : () => _read(_view!, page: _page - 1),
                          child: const Text('Anterior')),
                    if (_data?['has_more'] == true)
                      TextButton(
                          onPressed: _busy
                              ? null
                              : () => _read(_view!, page: _page + 1),
                          child: const Text('Siguiente'))
                  ]),
                const Text(proActivationMessage),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                          builder: (_) => const SupportScreen())),
                  icon: const Icon(Icons.support_agent),
                  label: const Text('Solicitar Pro por Soporte'),
                ),
                const PlanComparison(),
              ]));
  }
}
