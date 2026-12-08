import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/core_providers.dart';
import '../auth/presentation/providers/session_provider.dart';

class ReportAction extends ConsumerWidget {
  const ReportAction(
      {super.key,
      required this.contentType,
      required this.contentRef,
      this.compact = false});
  final String contentType;
  final String contentRef;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> report() async {
      final account = ref.read(sessionProvider).valueOrNull?.id;
      if (account == null) return;
      final sent = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _ReportForm(
            type: contentType, reference: contentRef, account: account),
      );
      if (sent == true &&
          context.mounted &&
          ref.read(sessionProvider).valueOrNull?.id == account) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Recibimos tu reporte.')));
      }
    }

    const icon = Icon(Icons.flag_outlined);
    return compact
        ? IconButton(tooltip: 'Reportar', icon: icon, onPressed: report)
        : TextButton.icon(
            icon: icon, label: const Text('Reportar'), onPressed: report);
  }
}

class _ReportForm extends ConsumerStatefulWidget {
  const _ReportForm(
      {required this.type, required this.reference, required this.account});
  final String type;
  final String reference;
  final String account;
  @override
  ConsumerState<_ReportForm> createState() => _ReportFormState();
}

class _ReportFormState extends ConsumerState<_ReportForm> {
  final reason = TextEditingController();
  final cancel = CancelToken();
  String? error;
  bool sending = false;

  @override
  void dispose() {
    cancel.cancel();
    reason.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (sending ||
        ref.read(sessionProvider).valueOrNull?.id != widget.account) {
      return;
    }
    final text = reason.text.trim();
    if (text.isEmpty) {
      setState(() => error = 'Escribe el motivo del reporte.');
      return;
    }
    setState(() {
      sending = true;
      error = null;
    });
    try {
      await ref.read(apiClientProvider).dio.post('/moderation/reports',
          cancelToken: cancel,
          data: {
            'content_type': widget.type,
            'content_ref': widget.reference,
            'reason': text
          });
      if (mounted && !cancel.isCancelled) Navigator.pop(context, true);
    } on DioException catch (failure) {
      if (mounted && !cancel.isCancelled) {
        setState(() {
          sending = false;
          error = switch (failure.response?.statusCode) {
            429 => 'Has enviado varios reportes. Espera un minuto.',
            404 => 'Este contenido ya no está disponible.',
            _ => 'No pudimos confirmar el envío. Revisa tu conexión.',
          };
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider, (_, next) {
      if (next.valueOrNull?.id != widget.account) {
        cancel.cancel();
        final route = ModalRoute.of(context);
        if (route != null && route.isActive) {
          Navigator.of(context).removeRoute(route);
        }
      }
    });
    return SafeArea(
        child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Reportar contenido',
                style: Theme.of(context).textTheme.titleLarge),
            const Text(
                'Explica el motivo sin incluir datos de salud ni información de contacto.'),
            const SizedBox(height: 12),
            TextField(
                controller: reason,
                enabled: !sending,
                maxLength: 300,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Motivo')),
            if (error != null) Semantics(liveRegion: true, child: Text(error!)),
            FilledButton(
                onPressed: sending ? null : submit,
                child: Text(sending ? 'Enviando…' : 'Enviar reporte')),
            TextButton(
                onPressed: sending ? null : () => Navigator.pop(context),
                child: const Text('Cancelar')),
          ]),
    ));
  }
}
