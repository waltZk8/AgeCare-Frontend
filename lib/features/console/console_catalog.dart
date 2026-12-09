import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'console_content.dart';
import '../marketplace/plan_comparison.dart';
import '../support/support_screen.dart';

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

const _catalogReference =
    'Artículos de referencia. AgeCare no vende ni procesa compras.';

class _Article {
  const _Article(this.name, this.category, this.description, this.price,
      {this.image, this.asset, this.shop});

  final String name, category, description;
  final int? price;
  final Uri? image, shop;
  final String? asset;

  static _Article? fromConsole(Map<String, dynamic> json) {
    final title = json['name'] ?? json['title'];
    final name = title is String ? title.trim() : null;
    final image = consoleLink(json['image_url']);
    if (name == null || name.isEmpty || image == null) return null;
    final price = json['price_clp'];
    return _Article(
      name,
      (json['category'] ?? '').toString(),
      (json['description'] ?? '').toString(),
      price is int && price >= 0 ? price : null,
      image: image,
      shop: consoleLink(json['external_url']),
    );
  }
}

const _ownCatalog = [
  _Article('Andador plegable con asiento', 'Movilidad',
      'Andador plegable con asiento para hacer pausas.', 64990,
      asset: 'andador.jpg'),
  _Article('Tensiómetro digital de muñeca', 'Monitoreo',
      'Tensiómetro digital con brazalete para la muñeca.', 34990,
      asset: 'tensiometro.jpg'),
  _Article(
      'Oxímetro de pulso', 'Monitoreo', 'Oxímetro portátil de dedo.', 15990,
      asset: 'oximetro.jpg'),
];

class ProductsScreen extends ConsumerWidget {
  const ProductsScreen({super.key, this.embedded = false});
  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feed = ref.watch(consoleFeedProvider(consoleProductsQuery));
    final products = [
      ...?feed.valueOrNull?.map(_Article.fromConsole).whereType<_Article>(),
      ..._ownCatalog,
    ].take(3).toList();
    final catalog = LayoutBuilder(builder: (context, bounds) {
      final columns = bounds.maxWidth >= 720 ? 3 : 2;
      return ListView(padding: const EdgeInsets.all(12), children: [
        Text(_catalogReference, style: Theme.of(context).textTheme.bodySmall),
        if (feed.isLoading) const LinearProgressIndicator(),
        const SizedBox(height: 12),
        for (var start = 0; start < products.length; start += columns)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = start; i < start + columns; i++)
                  Expanded(
                    child: i < products.length
                        ? _ArticleCard(article: products[i])
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
      ]);
    });
    return embedded
        ? catalog
        : Scaffold(
            appBar: AppBar(title: const Text('Artículos')),
            body: catalog,
          );
  }
}

class _ArticleCard extends StatelessWidget {
  const _ArticleCard({required this.article});
  final _Article article;

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => _ArticlePage(article: article))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ArticleImage(article: article),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (article.price case final price?)
                      Text(formatClp(price),
                          style: Theme.of(context).textTheme.titleMedium),
                    Text(article.name),
                    if (article.category.isNotEmpty)
                      Text(article.category,
                          style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}

class _ArticleImage extends StatelessWidget {
  const _ArticleImage({required this.article});
  final _Article article;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: colors.secondaryContainer,
      child: Center(
        child: Icon(Icons.inventory_2_outlined,
            size: 44, color: colors.onSecondaryContainer),
      ),
    );
    return AspectRatio(
      aspectRatio: 4 / 3,
      child: LayoutBuilder(builder: (context, bounds) {
        final pixels =
            (bounds.maxWidth * MediaQuery.devicePixelRatioOf(context))
                .ceil()
                .clamp(1, 1600);
        if (article.image case final url?) {
          return Image.network(url.toString(),
              fit: BoxFit.contain,
              cacheWidth: pixels,
              errorBuilder: (_, __, ___) => placeholder);
        }
        if (article.asset case final asset?) {
          return Image.asset('assets/articulos/$asset',
              fit: BoxFit.contain,
              cacheWidth: pixels,
              errorBuilder: (_, __, ___) => placeholder);
        }
        return placeholder;
      }),
    );
  }
}

class _ArticlePage extends ConsumerWidget {
  const _ArticlePage({required this.article});
  final _Article article;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('Detalle del artículo')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // La foto no empuja «Me interesa» fuera de la pantalla.
                  Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                          maxHeight: MediaQuery.sizeOf(context).height * .36),
                      child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: _ArticleImage(article: article)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(article.name,
                      style: Theme.of(context).textTheme.headlineSmall),
                  if (article.price case final price?)
                    Text(formatClp(price),
                        style: Theme.of(context).textTheme.titleLarge),
                  if (article.category.isNotEmpty) Text(article.category),
                  const SizedBox(height: 12),
                  Text(article.description.isEmpty
                      ? 'La publicación no incluye una descripción adicional.'
                      : article.description),
                  const SizedBox(height: 12),
                  FilledButton(
                      onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                              builder: (_) => const SupportScreen())),
                      child: const Text('Me interesa')),
                  if (article.shop case final link?)
                    TextButton(
                      onPressed: () async {
                        var opened = false;
                        try {
                          opened = await ref
                              .read(consoleLinkOpenerProvider)
                              .open(link);
                        } catch (_) {
                          // El navegador puede no estar disponible.
                        }
                        if (!opened && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('No pudimos abrir la tienda.')),
                          );
                        }
                      },
                      child: const Text('Ver en la tienda'),
                    ),
                  Text(_catalogReference,
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ),
        ),
      );
}
