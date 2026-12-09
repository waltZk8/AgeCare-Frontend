import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'console_content.dart';
import '../marketplace/plan_comparison.dart';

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

const proMonthlyClp = 2990;
const proYearlyClp = 29990;
const proActivationMessage =
    'Solicita Pro por Soporte. La activación es manual, después de confirmar el pago. La app no cobra.';

/// The commercial offer is defined in the app.
class PlansScreen extends StatelessWidget {
  const PlansScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Planes y precios')),
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Card(
              child: ListTile(
                  title: const Text('Gratis'), subtitle: Text(formatClp(0))),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Pro', style: Theme.of(context).textTheme.titleMedium),
                    Text('${formatClp(proMonthlyClp)} al mes o '
                        '${formatClp(proYearlyClp)} al año.'),
                    const SizedBox(height: 8),
                    const Text('Funciones de cuidadora'),
                    for (final row in PlanComparison.rows.where((r) => !r.free))
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(row.label),
                      ),
                  ],
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(proActivationMessage),
            ),
          ]),
        ),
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
  const ProductsScreen({super.key, this.embedded = false});
  final bool embedded;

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

    Widget productCard(Map<String, dynamic> product) {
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
            subtitle:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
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
    }

    final feed = ref.watch(consoleFeedProvider(consoleProductsQuery));
    final products = feed.valueOrNull ?? const [];
    final catalog = feed.isLoading
        ? const Center(child: CircularProgressIndicator())
        : ListView(padding: const EdgeInsets.all(16), children: [
            if (products.isEmpty)
              const Text('Aún no hay artículos publicados.'),
            for (final product in products) productCard(product),
          ]);
    return embedded
        ? catalog
        : Scaffold(
            appBar: AppBar(title: const Text('Artículos')),
            body: catalog,
          );
  }
}
