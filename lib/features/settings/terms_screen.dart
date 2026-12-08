import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/providers/core_providers.dart';
import '../auth/presentation/providers/session_provider.dart';
import '../notifications/call_actions.dart';
import 'terms_gate.dart';

String _documentTitle(String kind) {
  final name = kind.toLowerCase();
  if (name.contains('priv')) return 'Política de privacidad';
  if (name.contains('term')) return 'Términos de uso';
  return kind;
}

class TermsScreen extends ConsumerStatefulWidget {
  const TermsScreen({super.key, this.requiredGate = false});
  final bool requiredGate;

  @override
  ConsumerState<TermsScreen> createState() => _TermsScreenState();
}

class _TermsScreenState extends ConsumerState<TermsScreen> {
  String? _reviewedVersion;
  bool _busy = false;

  Future<void> _accept(String userId, String version) async {
    setState(() => _busy = true);
    try {
      final accepted = await ref
          .read(apiClientProvider)
          .dio
          .post<Map<String, dynamic>>('/terms/accept',
              data: {'version': version}).timeout(const Duration(seconds: 10));
      if (accepted.data?['accepted'] != true) {
        throw StateError('Sin confirmación');
      }
      if (!mounted || ref.read(sessionProvider).valueOrNull?.id != userId) {
        return;
      }
      rememberTerms(
          ref.read(termsKnown), ref.read(termsWritePending), userId, false);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'No pudimos confirmar la aceptación. Revisa la versión vigente.'),
        ));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _reviewedVersion = null;
        });
        ref.invalidate(termsDecisionProvider(userId));
      }
    }
  }

  Future<void> _openTerms(Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // The selectable link remains available if the device has no browser.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content:
            Text('No pudimos abrir el navegador. Puedes copiar el enlace.'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(sessionProvider).valueOrNull?.id;
    if (userId == null) return const SizedBox.shrink();
    final terms = ref.watch(termsDecisionProvider(userId));
    return PopScope(
      canPop: !widget.requiredGate,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !widget.requiredGate,
          title: const Text('Términos de uso'),
        ),
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(20), children: [
          if (widget.requiredGate) ...[
            Semantics(
              header: true,
              child: Text(
                'Para continuar, acepta los términos de uso y la política de privacidad.',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: 16),
            const CallActions(),
            const SizedBox(height: 16),
          ],
          ...terms.when(
            loading: () => const [
              LinearProgressIndicator(),
              SizedBox(height: 12),
              Text('Consultando los documentos vigentes…'),
            ],
            error: (_, __) => [_retry(userId)],
            data: (decision) {
              final data = decision.data;
              if (data == null) {
                return [
                  Text(decision.pending
                      ? 'Queda una aceptación pendiente. Conéctate para leer los documentos.'
                      : 'No pudimos consultar los documentos.'),
                  _retry(userId),
                ];
              }
              if (data['configured'] != true) {
                return const [
                  Text('Aún no hay términos publicados.'),
                ];
              }
              final version = data['version'];
              if (version is! String || version.isEmpty) {
                return [_retry(userId)];
              }
              final url = data['url'] as String? ?? '';
              final link = Uri.tryParse(url);
              final documents =
                  (data['documents'] as List? ?? []).whereType<Map>();
              final reviewKey = '$userId:$version';
              return [
                if (documents.isEmpty) Text('Versión $version'),
                for (final doc in documents) ...[
                  Text(
                      '${_documentTitle('${doc['document']}')} · versión ${doc['version']}',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  ..._legalContent(context, '${doc['content'] ?? ''}'),
                  const SizedBox(height: 16),
                ],
                if (url.isNotEmpty) ...[
                  if (link != null &&
                      link.scheme == 'https' &&
                      link.hasAuthority)
                    OutlinedButton.icon(
                      onPressed: () => _openTerms(link),
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Abrir documento en el navegador'),
                    ),
                  SelectableText(url),
                  TextButton(
                    onPressed: () =>
                        Clipboard.setData(ClipboardData(text: url)),
                    child: const Text('Copiar enlace'),
                  ),
                ],
                if (decision.pending) ...[
                  CheckboxListTile(
                    title: const Text('He leído esta versión de los términos'),
                    value: _reviewedVersion == reviewKey,
                    onChanged: _busy
                        ? null
                        : (checked) => setState(() => _reviewedVersion =
                            checked == true ? reviewKey : null),
                  ),
                  FilledButton(
                    onPressed: _busy || _reviewedVersion != reviewKey
                        ? null
                        : () => _accept(userId, version),
                    child: Text(widget.requiredGate
                        ? 'Aceptar y continuar'
                        : 'Aceptar términos'),
                  ),
                ] else
                  const Text('Ya aceptaste esta versión.'),
              ];
            },
          ),
          if (widget.requiredGate) ...[
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : () => ref.read(sessionProvider.notifier).logout(),
              child: const Text('Cerrar sesión'),
            ),
          ],
        ])),
      ),
    );
  }

  Iterable<Widget> _legalContent(BuildContext context, String text) sync* {
    for (final block in text.split(RegExp(r'\n\s*\n|\n(?=#{1,6} )'))) {
      final lines = block.trim().split('\n');
      final heading = RegExp(r'^#{1,6}\s+');
      final isHeading = heading.hasMatch(lines.first);
      if (isHeading) {
        yield Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 6),
          child: Text(lines.first.replaceFirst(heading, ''),
              style: Theme.of(context).textTheme.titleMedium),
        );
      }
      final body = (isHeading ? lines.skip(1) : lines).join('\n').trim();
      if (body.isNotEmpty) {
        yield Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SelectableText(body),
        );
      }
    }
  }

  Widget _retry(String user) => TextButton(
        onPressed: () => ref.invalidate(termsDecisionProvider(user)),
        child: const Text('Reintentar consulta'),
      );
}
