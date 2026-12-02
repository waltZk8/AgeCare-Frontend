import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'console_content.dart';

const consolePlansQuery = (path: 'plans', kind: null);
const consoleProductsQuery = (path: 'products', kind: null);

/// Pesos chilenos con separador de miles.
String formatClp(int value) {
  final digits = '$value';
  final buffer = StringBuffer(r'$');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return '$buffer';
}

class _FeedList extends ConsumerWidget {
  const _FeedList(
      {required this.title,
      required this.query,
      required this.empty,
      required this.itemBuilder,
      this.footer});
  final String title;
  final ConsoleFeedQuery query;
  final String empty;
  final Widget Function(BuildContext, Map<String, dynamic>) itemBuilder;
  final String? footer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feed = ref.watch(consoleFeedProvider(query));
    final items = feed.valueOrNull ?? const [];
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: feed.isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (items.isEmpty) Text(empty),
              for (final item in items) itemBuilder(context, item),
              if (footer != null)
                Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(footer!)),
            ]),
    );
  }
}

/// Precios informados por la consola. La app no vende ni activa planes.
class PlansScreen extends StatelessWidget {
  const PlansScreen({super.key});

  @override
  Widget build(BuildContext context) => _FeedList(
        title: 'Planes y precios',
        query: consolePlansQuery,
        empty: 'Aún no hay planes publicados.',
        footer:
            'La app todavía no cobra ni activa planes: los precios son informativos.',
        itemBuilder: (context, plan) {
          final price = plan['price_clp'];
          return Card(
            child: ListTile(
              title: Text('${plan['name'] ?? plan['plan']}'),
              subtitle: Text(plan['is_paid'] == false || price == 0
                  ? 'Sin costo'
                  : price is int
                      ? '${formatClp(price)} al mes'
                      : 'Precio por confirmar'),
            ),
          );
        },
      );
}

abstract interface class ConsoleLinkOpener {
  Future<bool> open(Uri uri);
}

class _ExternalLinkOpener implements ConsoleLinkOpener {
  const _ExternalLinkOpener();
  @override
  Future<bool> open(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);
}

final consoleLinkOpenerProvider =
    Provider<ConsoleLinkOpener>((_) => const _ExternalLinkOpener());

class ProductsScreen extends ConsumerWidget {
  const ProductsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> open(Uri link) async {
      var opened = false;
      try {
        opened = await ref.read(consoleLinkOpenerProvider).open(link);
      } catch (_) {
        // El navegador puede no estar disponible.
      }
      if (!opened && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No pudimos abrir la tienda.')));
      }
    }

    return _FeedList(
      title: 'Artículos recomendados',
      query: consoleProductsQuery,
      empty: 'Aún no hay artículos publicados.',
      itemBuilder: (context, product) {
        final price = product['price_clp'];
        final link = consoleLink(product['external_url']);
        final image = consoleLink(product['image_url']);
        final origin = [product['category'], product['vendor']]
            .whereType<String>()
            .where((value) => value.isNotEmpty)
            .join(' · ');
        return Card(
          clipBehavior: Clip.antiAlias,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (image != null)
              Image.network('$image',
                  height: 160,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink()),
            ListTile(
              title: Text('${product['name'] ?? product['title'] ?? ''}'),
              subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (origin.isNotEmpty) Text(origin),
                    if (price is int) Text(formatClp(price)),
                  ]),
            ),
            if (link != null)
              TextButton(
                  onPressed: () => open(link),
                  child: const Text('Ver en la tienda')),
          ]),
        );
      },
    );
  }
}
