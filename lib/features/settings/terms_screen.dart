import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/core_providers.dart';
import '../auth/presentation/providers/session_provider.dart';

final _termsProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, userId) async {
  final response = await ref
      .watch(apiClientProvider)
      .dio
      .get<Map<String, dynamic>>('/terms/current');
  return response.data!;
});

String _documentTitle(String kind) {
  final name = kind.toLowerCase();
  if (name.contains('priv')) return 'Política de privacidad';
  if (name.contains('term')) return 'Términos de uso';
  return kind;
}

class TermsScreen extends ConsumerStatefulWidget {
  const TermsScreen({super.key});

  @override
  ConsumerState<TermsScreen> createState() => _TermsScreenState();
}

class _TermsScreenState extends ConsumerState<TermsScreen> {
  String? _reviewedVersion;
  bool _busy = false;

  Future<void> _accept(String userId, String version) async {
    setState(() => _busy = true);
    try {
      await ref
          .read(apiClientProvider)
          .dio
          .post('/terms/accept', data: {'version': version});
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
        ref.invalidate(_termsProvider(userId));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(sessionProvider).valueOrNull?.id;
    if (userId == null) return const SizedBox.shrink();
    final terms = ref.watch(_termsProvider(userId));
    return Scaffold(
      appBar: AppBar(title: const Text('Términos de uso')),
      body: terms.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(_termsProvider(userId)),
            child: const Text('Reintentar consulta'),
          ),
        ),
        data: (data) {
          if (data['configured'] != true) {
            return const Center(child: Text('Aún no hay términos publicados.'));
          }
          final version = data['version'] as String;
          final url = data['url'] as String? ?? '';
          final documents = data['documents'] as List<dynamic>? ?? const [];
          final pending = data['requires_acceptance'] == true;
          final reviewKey = '$userId:$version';
          return ListView(padding: const EdgeInsets.all(20), children: [
            if (documents.isEmpty) Text('Versión $version'),
            for (final document in documents) ...[
              Text(
                  '${_documentTitle('${document['document']}')} · versión ${document['version']}',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              SelectableText('${document['content'] ?? ''}'),
              const SizedBox(height: 20),
            ],
            if (url.isNotEmpty) ...[
              const Text(
                  'Copia el enlace para leer los términos en tu navegador.'),
              SelectableText(url),
              TextButton(
                onPressed: () => Clipboard.setData(ClipboardData(text: url)),
                child: const Text('Copiar enlace'),
              ),
            ],
            if (pending) ...[
              CheckboxListTile(
                title: const Text('He leído esta versión de los términos'),
                value: _reviewedVersion == reviewKey,
                onChanged: _busy
                    ? null
                    : (checked) => setState(() =>
                        _reviewedVersion = checked == true ? reviewKey : null),
              ),
              FilledButton(
                onPressed: _busy || _reviewedVersion != reviewKey
                    ? null
                    : () => _accept(userId, version),
                child: const Text('Aceptar términos'),
              ),
            ] else
              const Text('Ya aceptaste esta versión.'),
          ]);
        },
      ),
    );
  }
}
