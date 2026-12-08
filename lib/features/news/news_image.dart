part of 'news_screen.dart';

/// Lets widget tests provide a memory image or a controlled decode failure.
final newsImageSourceProvider =
    Provider<ImageProvider<Object> Function(Uri uri, int cacheWidth)?>(
  (_) => null,
);

class _NewsImage extends ConsumerWidget {
  const _NewsImage({required this.item, required this.uri});

  final NewsItem item;
  final Uri uri;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final override = ref.watch(newsImageSourceProvider);
    final placeholder = ColoredBox(
      color: _newsFill(context, _NewsColors.cream),
      child: Center(
        child: ExcludeSemantics(child: _NewsCategoryIcon(item.category)),
      ),
    );
    final semanticLabel = 'Imagen de la noticia: ${item.title}';
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: AspectRatio(
        key: const ValueKey('news-image-frame'),
        aspectRatio: 16 / 9,
        child: LayoutBuilder(builder: (context, limits) {
          final cacheWidth =
              (limits.maxWidth * MediaQuery.devicePixelRatioOf(context))
                  .ceil()
                  .clamp(1, 1600);
          Widget frame(BuildContext context, Widget child, int? frame,
                  bool synchronous) =>
              frame == null && !synchronous ? placeholder : child;

          Widget error(BuildContext context, Object error, StackTrace? stack) =>
              placeholder;

          Widget loading(
              BuildContext context, Widget child, ImageChunkEvent? chunk) {
            if (chunk == null) return child;
            final total = chunk.expectedTotalBytes;
            if ((total == null || total <= 0) && reduceMotion) {
              return placeholder;
            }
            return Stack(
              fit: StackFit.expand,
              children: [
                placeholder,
                Align(
                  alignment: Alignment.bottomCenter,
                  child: LinearProgressIndicator(
                    value: total != null && total > 0
                        ? (chunk.cumulativeBytesLoaded / total).clamp(0.0, 1.0)
                        : null,
                    color: _NewsColors.action,
                    semanticsLabel: 'Cargando imagen',
                  ),
                ),
              ],
            );
          }

          if (override != null) {
            return Image(
              image: override(uri, cacheWidth),
              fit: BoxFit.cover,
              semanticLabel: semanticLabel,
              frameBuilder: frame,
              loadingBuilder: loading,
              errorBuilder: error,
            );
          }
          return Image.network(
            uri.toString(),
            cacheWidth: cacheWidth,
            fit: BoxFit.cover,
            semanticLabel: semanticLabel,
            frameBuilder: frame,
            loadingBuilder: loading,
            errorBuilder: error,
          );
        }),
      ),
    );
  }
}
